FactoryBot.define do
  factory :payway_v2_saved_payment_source, class: Spree::PaymentSources::PaywayV2 do
    user
    association(:payment_method, factory: :payway_v2_gateway)
    kind { 'account' }
    state { 'active' }
    sequence(:gateway_payment_profile_id) { |n| "PWT#{n}6451397B0BC9E807" }
    expires_at { 90.days.from_now }
    private_metadata { { 'ctid' => 'BMPctid0001', 'token_flag' => 'CITI_FLEX' } }
    public_metadata { { 'masked_number' => '*****1481', 'currency' => 'USD' } }

    trait :card do
      kind { 'card' }
      expires_at { nil }
      public_metadata { { 'masked_number' => '**** **** **** 1242', 'card_type' => 'Visa', 'currency' => 'USD' } }
    end
  end
end
