require 'xcodeproj'

project = Xcodeproj::Project.open('AppVersionDemo.xcodeproj')
project.targets.each do |target|
  target.frameworks_build_phase.files.select(&:product_ref).each(&:remove_from_project)
  target.dependencies.select(&:product_ref).each(&:remove_from_project)
  target.package_product_dependencies.clear
end
project.root_object.package_references.clear
project.main_group['Packages']&.remove_from_project
tests = project.targets.find { |target| target.name == 'AppVersionDemoTests' }
tests.source_build_phase.add_file_reference(project.main_group.new_file('PodConsumerTests.swift'))
project.save
