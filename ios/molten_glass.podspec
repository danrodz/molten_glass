Pod::Spec.new do |s|
  s.name             = 'molten_glass'
  s.version          = '0.0.1'
  s.summary          = "Apple's Liquid Glass (UIGlassEffect) for Flutter."
  s.description      = <<-DESC
Hosts UIVisualEffectView with UIGlassEffect and UIGlassContainerEffect on iOS 26
and later, driven from Flutter.
                       DESC
  s.homepage         = 'https://pub.dev/packages/molten_glass'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'molten_glass authors' => 'authors@example.invalid' }
  s.source           = { :path => '.' }
  s.source_files     = 'molten_glass/Sources/molten_glass/**/*.swift'
  s.resource_bundles = { 'molten_glass_privacy' => ['molten_glass/Sources/molten_glass/PrivacyInfo.xcprivacy'] }
  s.dependency 'Flutter'
  s.platform = :ios, '13.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'
end
