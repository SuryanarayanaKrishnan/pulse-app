/// Release switch for the wealth readers: policy and deposit mail turned
/// into Wealth suggestions (#554, #555) and the bond, NCD and gold bond
/// rows of an NSDL or CDSL statement (#555).
///
/// The readers are still under the 95% gate on unseen mail, so they are off
/// unless a build asks for them with `--dart-define=PULSE_WEALTH_READERS=true`.
/// Off, insurance and deposit mail is still kept out of spending, and a
/// CAMS/KFintech fund statement still imports; nothing is suggested from
/// mail and a depository statement reads as "not a fund statement".
const bool kWealthReadersOn = bool.fromEnvironment(
  'PULSE_WEALTH_READERS',
  defaultValue: false,
);
