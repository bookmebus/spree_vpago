require 'bigdecimal'
require 'faraday'
require 'json'

module Vpago
  class StapleportCheckout
    class Error < StandardError; end

    USDT = '0x55d398326f99059ff775485246999027b3197955'.freeze
    ADDRESS = /\A0x[0-9a-f]{40}\z/i
    UNITS = /\A(?:0|[1-9]\d{0,77})\z/

    def initialize(payment, treasury:, channel:, http: nil)
      @payment = payment
      @treasury = treasury.to_s.downcase
      @channel = channel
      raise Error unless address?(@treasury) && channel.is_a?(String) && channel.match?(/\A[a-f0-9]{32}\z/)

      @http = http || Faraday.new(url: 'https://api.stapleport.com/v1/', request: {
        open_timeout: HttpTimeouts::OPEN_TIMEOUT, timeout: HttpTimeouts::TIMEOUT
      })
    end

    def create
      terms = quote
      payload = { kind: 'order', chain_id: 56, token: USDT, treasury: @treasury,
                  channel: @channel, expect_amount: terms.to_s('F') }
      order = parse(@http.post('orders', JSON.generate(payload), 'Content-Type' => 'application/json'))
      invoice = validate(order, terms)
      raise Error unless order['status'] == 'pending' && invoice['expires_at'] > now

      invoice
    end

    def check(invoice)
      terms = quote
      id = invoice.fetch('id')
      raise Error unless valid_id?(id)

      order = parse(@http.get("orders/#{id}", { chain_id: 56, fresh: 1 }))
      raise Error unless validate(order, terms) == invoice

      return :review unless %w[pending funded executed].include?(order['status']) && now < invoice['expires_at']

      received = units(order['live_received']) - units(invoice['received_base'])
      due = units(invoice['expect_amount'])
      return :review if received.negative? || received > due
      return :exact_receipt if received == due

      received.zero? ? :pending : :partial
    end

    private

    def quote
      amount = @payment.amount
      raise Error unless @payment.persisted? && @payment.checkout? && @payment.order.currency == 'USD' &&
                         amount.is_a?(BigDecimal) && amount.finite? && amount.positive? && amount.round(2) == amount

      amount
    end

    def parse(response)
      raise Error unless response.success?

      body = JSON.parse(response.body)
      raise Error unless body.is_a?(Hash) && body['success'] == true && body['order'].is_a?(Hash)

      body['order']
    rescue JSON::ParserError, TypeError
      raise Error
    end

    def now = (Time.now.to_r * 1000).to_i

    def units(value)
      raise Error unless value.is_a?(String) && UNITS.match?(value)

      value.to_i
    end

    def address?(value)
      value.is_a?(String) && ADDRESS.match?(value) && !value.match?(/\A0x0{40}\z/i)
    end

    def valid_id?(id)
      id.is_a?(String) && id.match?(/\A[a-zA-Z0-9_-]{4,40}\z/)
    end

    def validate(order, amount)
      id = order['id']
      wallet = order['wallet_address'].to_s.downcase
      token = order['token']
      expiry = order['expires_at']
      raise Error unless valid_id?(id) && order['checkout_url'] == "https://collect.stapleport.com/#/checkout/56/#{id}"
      raise Error unless order['kind'] == 'order' && order['chain_id'] == 56 && order['channel'] == @channel &&
                         order['treasury'].to_s.downcase == @treasury && address?(wallet) && wallet != @treasury
      raise Error unless token.is_a?(Hash) && token['address'].to_s.downcase == USDT && token['decimals'] == 18 &&
                         token['symbol'] == 'USDT' && token['is_native'] == false
      raise Error unless expiry.is_a?(Hash) && expiry['ms'].is_a?(Integer) && expiry['ms'] <= now + 1_815_000
      raise Error unless units(order['expect_amount']) == amount * 10**18

      units(order['received_base'])
      order.slice('id', 'checkout_url', 'channel', 'expect_amount', 'received_base').merge(
        'payment_id' => @payment.id, 'treasury' => @treasury, 'wallet' => wallet, 'expires_at' => expiry['ms']
      )
    end
  end
end
