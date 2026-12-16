# Receipt fixtures

* `noon/`: five anonymised plain-text renderings of real noon emails (names,
  address, phone, email, order ids replaced with invented values; amounts
  invented). Checked: no real identifiers.
* `synthetic/`: INVENTED Talabat and Careem emails that mimic typical receipt
  structure. No real emails were available; the real layouts are UNVERIFIED.
* `synthetic/stripe_subscription_receipt.*` (#494): an INVENTED subscription
  receipt in the shape a business billed through Stripe sends (sender name is
  the business, address is Stripe's, US dollar amounts, VAT line, "Visa -
  4242" payment method). Account, receipt and invoice numbers and amounts
  are made up; 4242 is Stripe's public test card ending.
