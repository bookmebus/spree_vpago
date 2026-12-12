require 'spec_helper'

RSpec.describe Vpago::PaymentSourcesRemoverJob, type: :job do
  it 'removes all of the user saved items' do
    service = instance_double(Vpago::PaymentSources::RemoveAllForUser)
    allow(Vpago::PaymentSources::RemoveAllForUser).to receive(:new).and_return(service)
    expect(service).to receive(:call).with(user_id: 7).and_return(Spree::ServiceModule::Result.new(true, nil, nil))

    described_class.perform_now(7)
  end

  it 'raises so Sidekiq retries while any removal failed' do
    failed = Spree::ServiceModule::Result.new(false, nil, Spree::ServiceModule::ResultError.new('Could not remove payment sources 1'))
    allow(Vpago::PaymentSources::RemoveAllForUser).to receive(:new).and_return(instance_double(Vpago::PaymentSources::RemoveAllForUser, call: failed))

    expect { described_class.perform_now(7) }.to raise_error(described_class::RemovalFailed)
  end
end
