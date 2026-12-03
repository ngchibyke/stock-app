import 'dart:async';

// Smile ID's screens are built on Flutter's own Material library, not material_ui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as flutter_material;
import 'package:flutter/foundation.dart';
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:usesmileid/usesmileid.dart';
import 'package:usesmileid_mlkit_face/usesmileid_mlkit_face.dart';
import 'package:usesmileid_vision_face/usesmileid_vision_face.dart';

import '../sell_models.dart';
import 'selfie_capture.dart';

typedef SmileResultHandler = void Function(
  UseSmileIDResult<JobSubmissionResponse> result,
);

/// Builds Smile ID's screens. A seam for tests: the real ones need the camera.
typedef SmileFlow = Widget Function(
  String token,
  IdentitySdk sdk,
  SmileResultHandler onResult,
);

/// The whole of what the app asks Smile ID's SDK to do: a selfie with liveness,
/// sent by the SDK straight to Smile ID with the job the server's token opened.
///
/// The NIN, the name and the consent are not set here: the server bound them
/// into the token when it asked for it, so the phone does not need them again.
/// A token without them makes the SDK refuse to start.
void configureSmileFlow(
  UseSmileIDFlowBuilder smile, {
  required String token,
  required IdentitySdk sdk,
  required SmileResultHandler onResult,
}) {
  smile.network((network) {
    network.config((config) {
      config.jobType = JobType.biometricKyc;
      config.token = token;
      config.partnerConfig((partner) {
        partner.partnerId = sdk.partnerId;
        partner.useSandbox = sdk.sandbox;
      });
      config.logging((logging) => logging.enabled = false);
    });
    network.cache((cache) => cache.enabled = false);
  });
  smile.config((config) {
    // The SDK's crash reports would go to a third party of Smile ID's.
    config.enableCrashReporting = false;
    config.allowScreenCapture = false;
    // Offline mode and skipped submission both leave the selfie on the phone.
    config.allowOfflineMode = false;
    config.skipApiSubmission = false;
    config.enableDebugMode = false;
  });
  smile.ml(
    (ml) => ml.analyzers(
      (analyzers) => analyzers.forCaptureType(
        CaptureType.selfie,
        (selfie) => selfie.add(
          defaultTargetPlatform == TargetPlatform.iOS
              ? const VisionFaceAnalyzerFactory()
              : const MlKitFaceAnalyzerFactory(),
        ),
      ),
    ),
  );
  smile.biometricKYCParams = BiometricKYCParams(
    idType: sdk.idType,
    idNumber: '',
    country: sdk.country,
  );
  smile.screens((screens) {
    screens.instructions();
    screens.capture((capture) {
      capture.captureType = CaptureType.selfie;
      capture.selfie((_) {});
    });
    screens.preview();
    screens.processing();
  });
  smile.onResult = onResult;
}

Widget _smileFlow(String token, IdentitySdk sdk, SmileResultHandler onResult) =>
    UseSmileIDBuilder(
      // The builder reads its settings once: a new token needs a new one.
      key: ValueKey(token),
      builder: (smile) =>
          configureSmileFlow(smile, token: token, sdk: sdk, onResult: onResult),
    );

/// Takes the selfie with Smile ID's SDK, on a screen of its own.
class SmileSelfieCapture implements SelfieCapture {
  const SmileSelfieCapture({this.flow = _smileFlow});

  final SmileFlow flow;

  @override
  Future<SelfieResult> capture(
    BuildContext context,
    IdentityStart start,
  ) async {
    final sdk = start.sdk;
    final supported =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (sdk == null || !supported) return SelfieResult.failed;

    // Leaving before the SDK reports anything is a cancellation.
    var result = SelfieResult.cancelled;
    final navigator = Navigator.of(context);
    late final Route<void> route;
    void onResult(UseSmileIDResult<JobSubmissionResponse> r) {
      result = switch (r) {
        UseSmileIDSuccess() => SelfieResult.done,
        UseSmileIDCancelled() => SelfieResult.cancelled,
        UseSmileIDFailure() || UseSmileIDCaptured() => SelfieResult.failed,
      };
      if (r case UseSmileIDFailure(:final error) when kDebugMode) {
        // The code only: it names the kind of fault and carries no personal data.
        debugPrint(
          'Smile ID failed: ${error is UseSmileIDException ? error.errorCode?.code : error.runtimeType}',
        );
      }
      // The SDK closes its screen right after this call. When it could not even
      // start, nothing does, so close it here if it is still open.
      scheduleMicrotask(() {
        if (route.isActive) navigator.removeRoute(route);
      });
    }

    route = MaterialPageRoute<void>(
      builder: (context) => Localizations.override(
        context: context,
        delegates: const [
          flutter_material.DefaultMaterialLocalizations.delegate,
        ],
        child: Scaffold(body: flow(start.sessionToken, sdk, onResult)),
      ),
    );
    await withLocationWithheld(() => navigator.push(route));
    return result;
  }
}

/// Runs [run] with the phone's location hidden from Dart code.
///
/// Smile ID's SDK attaches the last known location to a job whenever the app
/// already holds the location permission, and has no switch for it. This app
/// asks for location only to say whether it delivers there, and promises that it
/// stays on the phone, so the SDK is told the permission is not held.
Future<T> withLocationWithheld<T>(Future<T> Function() run) async {
  final real = GeolocatorPlatform.instance;
  GeolocatorPlatform.instance = _WithheldLocation();
  try {
    return await run();
  } finally {
    GeolocatorPlatform.instance = real;
  }
}

class _WithheldLocation extends GeolocatorPlatform {
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.denied;

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async => null;
}
