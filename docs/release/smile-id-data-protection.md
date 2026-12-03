# Smile ID in the app: data protection, for the DPO

**For the DPO and a lawyer. Not legal advice. NDPA 2023 is the primary law (NDPR also applies).**
Read from the source of `usesmileid` 12.4.1 on 2026-12-03. Nothing here has been observed on a phone
or against a Smile ID account.

## What leaves the phone, to Smile ID, during a seller's identity check

| Data | Notes |
|---|---|
| A selfie and a set of extra frames for liveness | straight to Smile ID; never to our server. The SDK writes them to the app's private storage and deletes them when the flow ends (success, failure or cancel). Whether a killed app leaves them behind is not verified |
| Device details | brand, model, hardware and build identifiers, OS version, memory, screen size, number of cameras, battery state, app package, version and installer, a count of SDK launches |
| Network details | the Wi-Fi network address of the phone, connection type, whether a VPN or proxy is in use, time zone and language |
| Device integrity signals | a device fingerprint (on iPhone the vendor identifier), the app's signing certificate digest, Play Integrity (Android) or App Attest (iPhone) results, root or tamper checks |
| Motion | accelerometer readings and phone orientation during the capture |
| Capture facts | timings, retries, settings of the flow |

Not sent by the phone: the NIN, the seller's name and the consent record. Our server bound them into
the session token when it asked for it (to be confirmed in the sandbox: see "Setting up Smile ID").

**Location is withheld.** The SDK attaches the last known location whenever the app already holds the
location permission, and has no switch for it. The app asks for location only for the delivery hint
and promises it stays on the phone, so during the capture the app tells the SDK the permission is not
held. This relies on how SDK 12.4.1 reads location (through the `geolocator` plugin). **Check it
again on every SDK upgrade, and confirm in the Smile ID portal that jobs carry no location.**

## What the app switches off

- SDK crash reporting (it reports to Smile ID through Sentry).
- Screenshots and screen recording of the selfie screens. On iPhone a screenshot cannot be blocked.
- SDK network logging and its HTTP cache.
- Offline mode and capture-without-sending, both of which would keep the selfie on the phone.

The SDK cannot be told to send less device, network, integrity or motion data.

## Permissions and declarations

| Platform | Declaration | Text shown or purpose |
|---|---|---|
| Android | `CAMERA` (already declared) | product photos and the identity selfie; asked for when the camera opens |
| iOS | `NSCameraUsageDescription` (reworded) | "The camera is used to take photos of the products you sell, and a selfie to confirm who you are when you become a seller." |
| iOS | `NSMotionUsageDescription` (new) | "Phone movement is read while you take your identity selfie, to check that a real person is there." |
| In app | identity notice (`identity_notice.dart`) | now names Smile ID and says phone details go with the selfie |

What the SDK adds to the Android app, read from the debug build of 2026-12-03:

| Added | By | What it means |
|---|---|---|
| `ACCESS_WIFI_STATE` (no prompt) | `network_info_plus`, which the SDK uses | reads the phone's Wi-Fi address. `CAMERA` and `ACCESS_NETWORK_STATE` were already there |
| A required rear camera (`android.hardware.camera`) | Smile ID's camera library | Google Play hides the app from devices without a rear camera, buyers included |
| Visibility of certain installed apps (`<queries>`) | Smile ID's bridge library | it checks for Google and Huawei services, the Play Store, and a fixed list of hooking, rooting and virtual-camera apps. **A check of what is installed on the phone: disclose it** |
| Sentry start-up providers | Smile ID's bridge (Sentry) | present in the app; with crash reporting off and no Sentry address set, nothing should be sent. Confirm on a device |
| ML Kit face detection through Google Play services | `usesmileid_mlkit_face` | the model is fetched by Play services; phones without Play services (Huawei) cannot take the selfie |

Unrelated to Smile ID but visible in the same manifest: `RECORD_AUDIO` and storage permissions come
from the `camera` plugin used for product photos, and the app records no audio.

## For the DPO to decide

1. **Lawful basis and consent.** The seller ticks our notice before typing the NIN; the server sends
   that consent to Smile ID. Smile ID's own consent screen is not shown. Is our wording enough for
   biometric data (sensitive personal data under NDPA), and does it cover the device data above?
2. **Data-processing agreement** with Smile ID: processor or controller for the device and integrity
   data, retention of selfies and NINs, sub-processors (Google for ML Kit and Play Integrity, Apple
   for App Attest).
3. **Transfers outside Nigeria:** where Smile ID stores selfies, NINs and device data.
4. **ML Kit** (Android face detection) runs on the phone, but Google's library may send its own usage
   figures to Google. Confirm and disclose.
5. **Store forms:** the updated drafts in `play-data-safety.md` and `apple-privacy-labels.md`, and
   Smile ID's own iOS privacy manifest (check it in the Xcode privacy report of a real build).
6. **Retention and erasure** at Smile ID when a seller deletes the account or a NIN is banned.
7. Whether an **impact assessment (DPIA)** is needed before launch. Biometric checks usually call
   for one.
