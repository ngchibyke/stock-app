/// The notice shown before the identity check.
///
/// FOR LEGAL REVIEW: this wording is a draft and is not legal advice. It lives in
/// one file so that it can be reviewed and changed without touching any screen.
/// [provider] receives what the capture SDK sends: keep the device information
/// point true when the SDK or its settings change.
abstract final class IdentityNotice {
  static const String provider = 'Smile ID';

  static const List<String> points = [
    'We ask this to stop scams and fake stores, and to keep buyers and sellers safe.',
    'Your NIN and a selfie are sent to $provider, who check them against NIMC records. We never see the selfie.',
    'With the selfie, $provider also receives details about your phone (such as its model, network address and movement during the capture) to detect fraud. We do not give it your location.',
    'We keep the result, your verified name and a fingerprint of your NIN that cannot be turned back into the number. We do not keep the NIN itself.',
    'If your account is closed for fraud, we keep the fingerprint so the same NIN cannot open another account. In any other case it is deleted with your account.',
    'Questions or complaints: contact support from the Account page.',
  ];
}
