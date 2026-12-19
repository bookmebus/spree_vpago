require_relative '../../../app/services/vpago/stapleport_checkout'

RSpec.describe Vpago::StapleportCheckout do
  let(:payment) do
    double(id: 42, persisted?: true, checkout?: true, order: double(currency: 'USD'), amount: BigDecimal('2.35'))
  end
  let(:http) { double }
  let(:treasury) { '0x' + 'a' * 40 }
  let(:channel) { 'b' * 32 }
  let(:checkout) { described_class.new(payment, treasury: treasury, channel: channel, http: http) }
  let(:due) { 2_350_000_000_000_000_000 }
  let(:order) do
    {
      'id' => 'Abcd123456', 'checkout_url' => 'https://collect.stapleport.com/#/checkout/56/Abcd123456',
      'wallet_address' => '0x' + 'c' * 40, 'treasury' => treasury, 'channel' => channel,
      'token' => { 'address' => described_class::USDT, 'decimals' => 18, 'symbol' => 'USDT', 'is_native' => false },
      'expect_amount' => due.to_s, 'received_base' => '17', 'kind' => 'order', 'chain_id' => 56,
      'status' => 'pending', 'expires_at' => { 'ms' => Time.now.to_i * 1000 + 300_000 }
    }
  end

  def response
    double(success?: true, body: JSON.generate(success: true, order: order))
  end

  before do
    allow(http).to receive(:post) { response }
    allow(http).to receive(:get).with('orders/Abcd123456', { chain_id: 56, fresh: 1 }) { response }
  end

  it 'sends a decimal amount on the same channel for retries' do
    expect(http).to receive(:post).twice do |path, body, _headers|
      expect(path).to eq('orders')
      expect(JSON.parse(body)).to include('expect_amount' => '2.35', 'channel' => channel, 'chain_id' => 56)
      response
    end
    expect(checkout.create).to eq(checkout.create)
  end

  [0, 1, -1, 100].zip(%i[pending partial review partial]).each do |delta, result|
    it "classifies a change of #{delta} units" do
      invoice = checkout.create
      order['live_received'] = (17 + delta).to_s
      expect(checkout.check(invoice)).to eq(result)
    end
  end

  it 'distinguishes an exact receipt from one unit too much' do
    invoice = checkout.create
    order['live_received'] = (17 + due).to_s
    expect(checkout.check(invoice)).to eq(:exact_receipt)
    order['live_received'] = (18 + due).to_s
    expect(checkout.check(invoice)).to eq(:review)
  end

  it 'requires manual review after expiry' do
    invoice = checkout.create
    allow(checkout).to receive(:now).and_return(invoice['expires_at'])
    expect(checkout.check(invoice)).to eq(:review)
    expect { checkout.create }.to raise_error(described_class::Error)
  end

  it 'rejects changed terms even if the amount received matches' do
    invoice = checkout.create
    order['live_received'] = (17 + due).to_s
    { 'chain_id' => 1, 'treasury' => '0x' + 'd' * 40, 'channel' => 'e' * 32, 'token' => {},
      'received_base' => '18', 'expect_amount' => '1', 'wallet_address' => '0x' + 'f' * 40,
      'checkout_url' => 'https://example.org/' }.each do |key, value|
      original = order[key]
      order[key] = value
      expect { checkout.check(invoice) }.to raise_error(described_class::Error)
      order[key] = original
    end
  end

  it 'rejects missing live data and invoices belonging to another payment' do
    invoice = checkout.create
    expect { checkout.check(invoice) }.to raise_error(described_class::Error)
    order['live_received'] = (17 + due).to_s
    expect { checkout.check(invoice.merge('payment_id' => 43)) }.to raise_error(described_class::Error)
  end

  it 'rejects non-USD orders and fractional cents before contacting the provider' do
    expect(http).not_to receive(:post)
    allow(payment).to receive(:amount).and_return(BigDecimal('1.001'), BigDecimal('1'))
    expect { checkout.create }.to raise_error(described_class::Error)
    allow(payment.order).to receive(:currency).and_return('KHR')
    expect { checkout.create }.to raise_error(described_class::Error)
  end
  it 'uses the versioned endpoints and bypasses cached status responses' do
    stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.post('/v1/orders') do |env|
        expect(env.request_headers['Content-Type']).to eq('application/json')
        [200, {}, response.body]
      end
      stub.get('/v1/orders/Abcd123456?chain_id=56&fresh=1') do
        order['live_received'] = '17'
        [200, {}, response.body]
      end
    end
    connection = Faraday.new(url: 'https://api.stapleport.com/v1/') { |client| client.adapter :test, stubs }
    client = described_class.new(payment, treasury: treasury, channel: channel, http: connection)
    expect(client.check(client.create)).to eq(:pending)
    stubs.verify_stubbed_calls
  end
end
