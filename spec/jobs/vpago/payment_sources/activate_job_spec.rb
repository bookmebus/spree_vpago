require 'spec_helper'

RSpec.describe Vpago::PaymentSources::ActivateJob, type: :job do
  let(:payment_method) { create(:payway_v2_gateway) }
  let(:attempt) { { 'user_id' => 1, 'payment_method_id' => payment_method.id, 'kind' => 'account', 'request_id' => 'R123456789' } }

  def result(success:, error: nil)
    Spree::ServiceModule::Result.new(success, nil, Spree::ServiceModule::ResultError.new(error))
  end

  it 'is enqueued on the payment_processing queue' do
    expect { described_class.perform_later(attempt: attempt) }.to have_enqueued_job(described_class).with(attempt: attempt).on_queue('payment_processing')
  end

  def stub_activate(result)
    service = instance_double(Vpago::PaymentSources::PaywayV2::Activate, call: result)
    allow(Vpago::PaymentSources::PaywayV2::Activate).to receive(:new).and_return(service)
    service
  end

  it "activates the attempt through its payment method's gateway" do
    expect(stub_activate(result(success: true))).to receive(:call).with(payment_method: payment_method, attempt: attempt.symbolize_keys)

    described_class.perform_now(attempt: attempt)
  end

  it 'drops an attempt whose payment method is gone' do
    expect(Vpago::PaymentSources::PaywayV2::Activate).not_to receive(:new)

    described_class.perform_now(attempt: attempt.merge('payment_method_id' => 0))
  end

  it 'retries while ABA has not issued the token yet' do
    stub_activate(result(success: false, error: Vpago::PaymentSources::TOKEN_NOT_ISSUED))

    expect { described_class.perform_now(attempt: attempt) }.to have_enqueued_job(described_class).with(attempt: attempt)
  end

  it "stops after its own attempts instead of handing the job to Sidekiq's retries" do
    stub_activate(result(success: false, error: Vpago::PaymentSources::TOKEN_NOT_ISSUED))
    job = described_class.new(attempt: attempt)
    job.exception_executions = { '[Vpago::PaymentSources::ActivateJob::NotActivatedYet]' => 4 }

    expect(VpagoLogger).to receive(:error).with(hash_including(label: 'Vpago::PaymentSources::ActivateJob gave up'))
    expect { job.perform_now }.not_to have_enqueued_job(described_class)
  end

  it 'gives up on an attempt that can never succeed' do
    stub_activate(result(success: false, error: :ctid_mismatch))

    expect { described_class.perform_now(attempt: attempt) }.not_to have_enqueued_job(described_class)
  end
end
