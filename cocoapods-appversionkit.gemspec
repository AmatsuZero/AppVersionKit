Gem::Specification.new do |spec|
  spec.name = 'cocoapods-appversionkit'
  spec.version = '0.1.0'
  spec.summary = 'Install the AppVersionKit call-site check in consuming Xcode app targets.'
  spec.authors = ['UgreenHome']
  spec.homepage = 'https://github.com/AmatsuZero/AppVersionKit'
  spec.license = 'Nonstandard' # Proprietary, as in the AppVersionKit Pod.
  spec.required_ruby_version = '>= 2.7'
  spec.files = Dir['CocoaPods/lib/*.rb', 'CocoaPods/scripts/*.sh']
  spec.require_paths = ['CocoaPods/lib']
  spec.add_runtime_dependency 'cocoapods', '~> 1.17'
end
