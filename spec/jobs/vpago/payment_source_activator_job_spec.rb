require 'spec_helper'

RSpec.describe Vpago::PaymentSourceActivatorJob, type: :job do
  let(:attempt) { { 'user_id' => 1, 'payment_method_id' => 2, 'kind' => 'account', 'request_id' => 'R123456789' } }

  def result(success:, error: nil)
    Spree::ServiceModule::Result.new(success, nil, Spree::ServiceModule::ResultError.new(error))
  end

  it 'is enqueued on the payment_processing queue' do
    expect { described_class.perform_later(attempt) }.to have_enqueued_job(described_class).with(attempt).on_queue('payment_processing')
  end

  def stub_activate(result)
    service = instance_double(Vpago::PaymentSources::Activate, call: result)
    allow(Vpago::PaymentSources::Activate).to receive(:new).and_return(service)
    service
  end

  it 'activates the attempt' do
    expect(stub_activate(result(success: true))).to receive(:call).with(attempt: attempt)

    described_class.perform_now(attempt)
  end

  it 'retries while ABA has not issued the token yet' do
    stub_activate(result(success: false, error: Vpago::PaymentSources::Activate::TOKEN_NOT_ISSUED))

    expect { described_class.perform_now(attempt) }.to have_enqueued_job(described_class).with(attempt)
  end

  it 'gives up on an attempt that can never succeed' do
    stub_activate(result(success: false, error: :ctid_mismatch))

    expect { described_class.perform_now(attempt) }.not_to have_enqueued_job(described_class)
  end
end
