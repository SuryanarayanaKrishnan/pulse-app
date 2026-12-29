/// Synthetic insurer, bank and card mails for the mail wiring tests
/// (#554, #555). Every name, number and amount here is made up.
library;

class TestMail {
  const TestMail(this.from, this.subject, this.body);
  final String from, subject, body;
}

/// A renewal confirmation for a policy the person already has.
const renewalMail = TestMail(
  '"Fidelity United" <policy.services@fidelityunited.ae>',
  'Your policy has been renewed',
  'Dear Policyholder,\n'
      'Your health insurance policy has been renewed. Please find your renewed policy schedule attached.\n'
      'Policy Number: HLT40021234\n'
      'Period of insurance: 28 Dec 2026 to 27/12/2027\n'
      'Total premium (incl. VAT): AED 3,527.00\n'
      'This is a system generated email, please do not reply.\n'
      'Regulated by the Central Bank of the UAE.',
);

/// A policy schedule from an insurer Pulse has no policy with.
const newPolicyMail = TestMail(
  '"Watania" <noreply@watania.ae>',
  'Your motor policy schedule',
  'Dear Policyholder,\n'
      'Your motor insurance policy has been issued. Please find your policy schedule attached.\n'
      'Policy Number: MOT55500777\n'
      'Period of insurance: Aug 19, 2026 to 18/08/2027\n'
      'Total premium (incl. VAT): Dhs 2,901.29\n'
      'Sum insured: AED 90,000\n'
      'This is a system generated email, please do not reply.\n'
      'Regulated by the Central Bank of the UAE.',
);

/// A premium receipt for a home policy.
const premiumMail = TestMail(
  '"ADNIC" <policy.services@adnic.ae>',
  'Payment confirmation',
  'Dear Sir/Madam,\n'
      'Thank you for your payment of AED 1199.00 towards your home insurance policy HLT-5986767.\n'
      'Your payment has been received successfully.\n'
      'This is a system generated email, please do not reply.\n'
      'Regulated by the Central Bank of the UAE.',
);

/// A bank's booking advice for a new term deposit.
const fdOpenedMail = TestMail(
  'Emirates NBD <noreply@emiratesnbd.com>',
  'Term Deposit booking confirmation',
  '<html><body><p>Dear Sir/Madam,</p>'
      '<p>Congratulations! Your new Term Deposit with Emirates NBD has been successfully created.</p>'
      '<table><tr><td>Deposit No</td><td>XXXX4184</td></tr>'
      '<tr><td>Amount</td><td>AED 100,000.00</td></tr>'
      '<tr><td>ROI</td><td>4.25 % per annum</td></tr>'
      '<tr><td>Value Date</td><td>15-Dec-2026</td></tr>'
      '<tr><td>Term</td><td>12 Months</td></tr>'
      '<tr><td>Due Date</td><td>15-Dec-2027</td></tr>'
      '<tr><td>Amount on Maturity</td><td>AED 104,250.00</td></tr></table>'
      '<p>Thank you for banking with Emirates NBD.</p>'
      '<p>This is a system generated mail. Please do not reply.</p></body></html>',
);

/// A one-line e-advice that names the deposit but shows no amount.
const fdOpenedNoAmountMail = TestMail(
  'Emirates NBD <noreply@emiratesnbd.com>',
  'Fixed deposit e-advice',
  'Dear Customer, the advice for your fixed deposit XXXX6397 opened today '
      'is attached. This is a system generated mail.',
);

/// The card alert for the premium in [premiumMail].
const premiumAlertMail = TestMail(
  'Emirates NBD <alerts@emiratesnbd.com>',
  'Transaction alert',
  'Dear Customer, Purchase of AED 1,199.00 with Credit Card ending 1234 at '
      'ADNIC INSURANCE, ABU DHABI. If you did not make this transaction, '
      'call 600 54 0000.',
);
