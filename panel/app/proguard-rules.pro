# kotlinx.serialization ships its own consumer rules.
#
# R8 full mode strips no-arg constructors from classes kept without a member clause.
# firebase-components:16.1.0 (pulled in by play-services-code-scanner) keeps ComponentRegistrar
# implementations by class name only, so MlKitInitProvider fails to instantiate
# CommonComponentRegistrar / VisionCommonRegistrar and GmsBarcodeScanning crashes with NPE.
-keep class * implements com.google.firebase.components.ComponentRegistrar {
    <init>();
}
