# frozen_string_literal: true

require 'cocoapods'
require 'digest'
require 'fileutils'

module AppVersionKitIntegration
  NAME = '[CP-User] Check AppVersionKit availability'
  SCRIPT = 'Target Support Files/AppVersionKit/check-availability.sh'
  CHECKER = 'AppVersionKit/Plugins/app-availability-check'

  def self.install(context)
    targets_by_project = Hash.new { |projects, path| projects[path] = [] }
    context.umbrella_targets.each do |umbrella|
      next unless umbrella.user_project

      targets = targets_by_project[umbrella.user_project.path]
      next unless umbrella.specs.any? { |spec| spec.root.name == 'AppVersionKit' }

      apps = umbrella.user_targets.select { |target| target.product_type == 'com.apple.product-type.application' }
      targets.concat(apps.map(&:uuid))
    end

    if targets_by_project.values.any? { |targets| !targets.empty? }
      unless (context.sandbox.root + CHECKER).executable?
        raise Pod::Informative, "AppVersionKit needs the packaged checker at #{CHECKER}. Install the binary Pod (0.4.0 or later)."
      end
      script = context.sandbox.root + SCRIPT
      FileUtils.mkdir_p(script.dirname)
      FileUtils.copy_file(File.expand_path('../scripts/check-availability.sh', __dir__), script)
    end

    targets_by_project.each do |path, enabled_targets|
      project = Xcodeproj::Project.open(path)
      project.native_targets.each do |target|
        managed = target.shell_script_build_phases.find { |phase| phase.name == NAME }
        if enabled_targets.include?(target.uuid)
          configure(target, managed)
        elsif managed
          managed.remove_from_project
        end
      end
      project.save if project.dirty?
    end
  end

  def self.configure(target, phase)
    unless phase
      # CocoaPods removes obsolete [CP-User] phases before this hook runs.
      # A stable UUID keeps repeated installs byte-identical and allows deintegration.
      uuid = Digest::SHA256.hexdigest("#{target.uuid}/cocoapods-appversionkit")[0, 24].upcase
      phase = Xcodeproj::Project::Object::PBXShellScriptBuildPhase.new(target.project, uuid)
      phase.initialize_defaults
      phase.name = NAME
      target.build_phases << phase
    end
    phase.shell_script = %(/bin/sh "$PODS_ROOT/#{SCRIPT}"\n)
    phase.show_env_vars_in_log = '0'
    phase.always_out_of_date = '1'
    phase.input_paths = ["$(PODS_ROOT)/#{SCRIPT}", "$(PODS_ROOT)/#{CHECKER}", '$(DERIVED_FILE_DIR)'] + source_inputs(target)
    Pod::Installer::UserProjectIntegrator::TargetIntegrator.reorder_script_phase(target, phase, :after_compile)
  end

  # Xcode's compiler list controls what the checker scans. These paths only grant
  # sandbox access. A project-wide input would also include in-tree build products.
  def self.source_inputs(target)
    refs = target.source_build_phase.files_references.compact.select { |ref| ref.path&.end_with?('.swift') }
    paths = refs.map(&:real_path)
    paths.concat(target.file_system_synchronized_groups.map { |group| Xcodeproj::Project::Object::GroupableHelper.real_path(group) })
    root = target.project.path.dirname
    paths.map do |path|
      next path.to_s unless path.absolute?

      relative = path.relative_path_from(root)
      parts = relative.each_filename.to_a
      entry = parts.size > 1 && parts.first != '..' ? parts.first : relative.to_s
      "$(PROJECT_DIR)/#{entry}"
    end.uniq.sort
  end
end

Pod::HooksManager.register('cocoapods-appversionkit', :post_install) do |context|
  AppVersionKitIntegration.install(context)
end
