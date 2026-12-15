require 'spec_helper'

RSpec.describe Vpago::PaymentSources::PaywayV2::Charge do
  subject(:charge) { described_class.call(payment: payment).value[:checker] }

  let(:payment_method) { create(:payway_v2_gateway, preferred_credentials_on_file_kind: 'account') }
  let(:user) { create(:user) }
  let(:order) { create(:order, user: user) }
  let(:saved) { create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method, expires_at: 5.days.from_now) }
  let(:source) { create(:payway_payment_source, payment_option: 'abapay_khqr', saved_payment_source: saved) }
  let(:payment) { create(:payway_v2_payment, order: order, payment_method: payment_method, source: source) }

  # Real checkers reading ABA's response shapes, so the codes themselves are covered.
  def stub_check(body, checker_class: Vpago::PaywayV2::TransactionStatusV2)
    body = body.to_json unless body.is_a?(String)
    allow_any_instance_of(checker_class).to receive(:check_remote_status).and_return(double(:response, body: body))
  end

  def v2_result(payment_status) = { status: { code: '00' }, data: { payment_status: payment_status } }
  def v2_error(code) = { status: { code: code } }

  def stub_purchase(**options)
    stub_credentials_client(Vpago::PaywayV2::Credentials::Purchase, **options)
  end

  it "sends the item's token with the payment number and returns ABA's check" do
    stub_check(v2_result('APPROVED'))
    posts = stub_purchase

    expect(charge).to be_success
    expect(posts.first[:body]).to include('tran_id' => payment.number, 'pwt' => saved.pwt, 'ctid' => saved.ctid)
    expect(payment.reload.transaction_response).to eq v2_result('APPROVED').deep_stringify_keys
  end

  it 'keeps the account 90 days from an approved charge, as ABA does' do
    stub_check(v2_result('APPROVED'))
    stub_purchase

    charge

    expect(saved.reload.expires_at).to be_within(1.minute).of(90.days.from_now)
  end

  it 'leaves the expiry alone when the charge is declined' do
    stub_check(v2_result('DECLINED'))
    stub_purchase

    expect { charge }.not_to(change { saved.reload.expires_at })
  end

  it 'retries while ABA reports the charge pending' do
    stub_check(v2_result('PENDING'))
    stub_purchase

    expect { charge }.to raise_error(ActiveMerchant::ConnectionError)
  end

  it 'retries when the charge response was lost and ABA has no transaction yet' do
    stub_check(v2_error('6'))
    stub_purchase(error: Faraday::TimeoutError.new('timeout'))

    expect { charge }.to raise_error(ActiveMerchant::ConnectionError)
  end

  it 'is final when ABA answered the charge and has no transaction for it' do
    stub_check(v2_error('6'))
    stub_purchase(response_body: { status: { code: '1', message: 'Token removed' } })

    expect(charge).not_to be_success
  end

  {
    'a server error' => { status: { code: '11' } },
    'the rate limit' => { status: { code: 429 } },
    'an unreadable reply' => '<html>502 Bad Gateway</html>'
  }.each do |description, body|
    it "retries when the check answers with #{description}" do
      stub_check(body)
      stub_purchase

      expect { charge }.to raise_error(ActiveMerchant::ConnectionError)
    end
  end

  it 'completes the payment on the retry after the check had failed' do
    stub_purchase
    stub_check(v2_error('11'))
    # The message PaymentProcessor looks for to let Sidekiq retry.
    expect { payment.process! }.to raise_error(Spree::Core::GatewayError, Spree.t(:unable_to_connect_to_gateway))

    stub_check(v2_result('APPROVED'))
    payment.process!
    expect(payment.reload).to be_completed
  end

  %w[DECLINED CANCELLED REFUNDED].each do |payment_status|
    it "is final when ABA reports the charge #{payment_status}" do
      stub_check(v2_result(payment_status))
      stub_purchase

      expect(charge).not_to be_success
    end
  end

  it 'is final for an error a retry cannot fix' do
    stub_check(v2_error('5'))
    stub_purchase

    expect(charge).not_to be_success
  end

  context 'when the payment has payouts, which ABA only reports through the v1 check' do
    before { payment.update!(preload_payout_ids: [1]) }

    def stub_v1_check(status)
      stub_check({ status: status }, checker_class: Vpago::PaywayV2::TransactionStatus)
    end

    it 'succeeds when ABA approved the charge' do
      stub_v1_check(0)
      stub_purchase

      expect(charge).to be_success
    end

    it 'retries when the check answers with a server error' do
      stub_v1_check(11)
      stub_purchase

      expect { charge }.to raise_error(ActiveMerchant::ConnectionError)
    end

    it 'retries when the charge response was lost and ABA has no transaction yet' do
      stub_v1_check(6)
      stub_purchase(error: Faraday::TimeoutError.new('timeout'))

      expect { charge }.to raise_error(ActiveMerchant::ConnectionError)
    end

    it 'is final when ABA answered the charge and has no transaction for it' do
      stub_v1_check(6)
      stub_purchase

      expect(charge).not_to be_success
    end
  end

  context 'when the customer paid another way before the retry' do
    before do
      stub_check(v2_error('6'))
      stub_purchase(error: Faraday::TimeoutError.new('timeout'))
      expect { payment.process! }.to raise_error(Spree::Core::GatewayError, Spree.t(:unable_to_connect_to_gateway))
    end

    let(:retried_payment) { Spree::Payment.find(payment.id) }

    it 'sends no charge for an order that is already complete' do
      order.update_columns(state: 'complete', completed_at: Time.current)
      posts = stub_purchase

      expect { retried_payment.process! }.to raise_error(Spree::Core::GatewayError)
      expect(posts).to be_empty
      expect(retried_payment.reload).to be_failed
    end

    it 'sends no charge once the customer started another payment' do
      create(:payway_v2_payment, order: order, payment_method: payment_method)
      posts = stub_purchase

      expect { retried_payment.process! }.to raise_error(Spree::Core::GatewayError)
      expect(posts).to be_empty
    end

    it 'sends the charge again when they did neither' do
      posts = stub_purchase
      stub_check(v2_result('APPROVED'))

      retried_payment.process!

      expect(posts.size).to eq 1
      expect(retried_payment.reload).to be_completed
    end
  end

  context 'when the item became unusable after the customer picked it' do
    before do
      payment
      saved.mark_removed!
      source.reload
    end

    it 'sends no charge, and fails when ABA has no transaction' do
      stub_check(v2_error('6'))
      expect(Vpago::PaywayV2::Credentials::Purchase).not_to receive(:new)

      expect(charge).not_to be_success
    end

    it 'succeeds when an earlier attempt had already charged it' do
      stub_check(v2_result('APPROVED'))
      expect(Vpago::PaywayV2::Credentials::Purchase).not_to receive(:new)

      expect(charge).to be_success
    end

    it 'retries while an earlier charge is still pending' do
      stub_check(v2_result('PENDING'))

      expect { charge }.to raise_error(ActiveMerchant::ConnectionError)
    end
  end
end
