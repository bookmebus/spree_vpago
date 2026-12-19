# Optional hosted USDT checkout

Use this service from a host application's authenticated checkout action for a dedicated manual payment method. It quotes 1 USDT per USD on BNB Smart Chain (56). Only enable it if the merchant accepts that pricing convention and has reviewed the provider, fees, network and treasury. No currency conversion, automatic fulfillment, refunds or gateway registration is included.

1. Load the persisted checkout payment through the authorized order. Verify its method, amount and the outstanding order balance. Under a lock, assign a unique private channel with `SecureRandom.hex(16)` once per payment and commit it before calling the API. Use a database uniqueness constraint. Keep the treasury in server configuration. Never accept these values from the payer.
2. Issue the invoice once and store the returned hash unchanged in private server-side storage keyed by payment ID. Serialize issuance per payment. Retry transient failures with the original channel. Keep the invoice ID and URL out of logs.

```ruby
checkout = Vpago::StapleportCheckout.new(payment, treasury: ENV.fetch('BSC_TREASURY'), channel: saved_channel)
invoice = checkout.create
```

3. Show the amount, USDT, BNB Smart Chain and deadline. Link only the authorized buyer to `invoice.fetch('checkout_url')` with `rel="noreferrer noopener"`. Ask them to return for a status check. If a wallet displays a warning, stop and investigate. Coinbase Wallet has previously flagged the domain.
4. Rebuild the service with the same payment and channel and call `checkout.check(saved_invoice)` from the server. Leave the payment unchanged on errors, including `Vpago::StapleportCheckout::Error` and `Faraday::Error`. Respect rate limits.

`:pending` and `:partial` mean the requested amount has yet to arrive. Route `:review` (including expiry and excess funds) to an operator. Reconcile outstanding transfers before issuing a replacement payment.

`:exact_receipt` means the provider reports the expected increase in cumulative receipts. This trusts the hosted API. Independently verify the wallet's association with the treasury, token, amount, timing and chain confirmations before recording a payment once in the host's manual reconciliation flow. Never invoke the default purchase path on return from checkout. No wallet key is needed by this service.
