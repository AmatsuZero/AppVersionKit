Pod::Spec.new do |s|
  s.name = 'GatedFeature'
  s.version = '0.0.1'
  s.summary = 'Local CocoaPods consumer for the AppVersionKit integration test.'
  s.homepage = 'https://github.com/AmatsuZero/AppVersionKit'
  s.author = 'UgreenHome'
  s.license = { :type => 'Proprietary' }
  s.source = { :git => "#{s.homepage}.git" }
  s.platform = :ios, '15.1'
  s.swift_version = '6.0'
  s.source_files = 'Feature.swift'
  s.dependency 'AppVersionKit'
  s.pod_target_xcconfig = {
    'OTHER_SWIFT_FLAGS' => '$(inherited) -load-plugin-executable "$(PODS_ROOT)/AppVersionKit/Plugins/AppVersionMacros#AppVersionMacros"'
  }
end
