require 'spec_helper'

RSpec.describe Vpago::PaymentSources::LinkToken do
  include ActiveSupport::Testing::TimeHelpers

  let(:attempt) { { user_id: 1, payment_method_id: 2, kind: 'card', request_id: 'R123456789' } }

  it 'round-trips an attempt' do
    expect(described_class.decode(described_class.generate(**attempt))).to eq attempt
  end

  it 'rejects a tampered token' do
    token = described_class.generate(**attempt)

    expect(described_class.decode("#{token}x")).to be_nil
  end

  it 'expires after an hour' do
    token = described_class.generate(**attempt)

    travel_to(61.minutes.from_now) { expect(described_class.decode(token)).to be_nil }
  end

  it "can still be read by ABA's callback after it expired" do
    token = described_class.generate(**attempt)

    travel_to(2.hours.from_now) { expect(described_class.decode(token, allow_expired: true)).to eq attempt }
  end

  it "stops working for ABA's callback a day after it expired" do
    token = described_class.generate(**attempt)

    travel_to((1.hour + 1.day + 1.minute).from_now) { expect(described_class.decode(token, allow_expired: true)).to be_nil }
  end

  it 'makes PayWay-valid request ids' do
    expect(described_class.new_request_id).to match(/\A[A-Za-z0-9]{5,24}\z/)
  end
end
