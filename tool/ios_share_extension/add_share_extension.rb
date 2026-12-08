# Adds the experimental HomeClip Share Extension to a `flutter create`
# iOS project. Runs on the macOS CI runner, where the xcodeproj gem is
# installed together with CocoaPods.
#
#   ruby tool/ios_share_extension/add_share_extension.rb generated/ios
require 'fileutils'
require 'xcodeproj'

ios_dir = File.expand_path(ARGV[0] || 'ios')
source_dir = File.expand_path(__dir__)
project_path = File.join(ios_dir, 'Runner.xcodeproj')
project = Xcodeproj::Project.open(project_path)

if project.targets.any? { |t| t.name == 'ShareExtension' }
  puts 'ShareExtension already present'
  exit 0
end

runner = project.targets.find { |t| t.name == 'Runner' } or abort('Runner target not found')
bundle_id = runner.build_configurations.first.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] || 'com.homeclip.homeclip'

# Files
ext_dir = File.join(ios_dir, 'ShareExtension')
FileUtils.mkdir_p(ext_dir)
%w[ShareViewController.swift Info.plist ShareExtension.entitlements].each do |name|
  FileUtils.cp(File.join(source_dir, name), File.join(ext_dir, name))
end
FileUtils.cp(File.join(source_dir, 'Runner.entitlements'), File.join(ios_dir, 'Runner', 'Runner.entitlements'))

group = project.main_group.new_group('ShareExtension', 'ShareExtension')
swift_ref = group.new_file('ShareViewController.swift')
group.new_file('Info.plist')
group.new_file('ShareExtension.entitlements')
runner_group = project.main_group['Runner']
runner_group.new_file('Runner.entitlements') if runner_group

# Target
ext = project.new_target(:app_extension, 'ShareExtension', :ios, '16.0')
ext.add_file_references([swift_ref])
ext.build_configurations.each do |config|
  s = config.build_settings
  # Explicit name: otherwise the product is called just ".appex" and Xcode
  # fails with "Multiple commands produce .../.appex".
  s['PRODUCT_NAME'] = 'ShareExtension'
  s['PRODUCT_MODULE_NAME'] = 'ShareExtension'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = "#{bundle_id}.ShareExtension"
  s['INFOPLIST_FILE'] = 'ShareExtension/Info.plist'
  s['CODE_SIGN_ENTITLEMENTS'] = 'ShareExtension/ShareExtension.entitlements'
  s['SWIFT_VERSION'] = '5.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '16.0'
  # Must match the app's version, otherwise Xcode warns/rejects the bundle.
  s['MARKETING_VERSION'] = ENV.fetch('APP_VERSION', '1.0.0')
  s['CURRENT_PROJECT_VERSION'] = ENV.fetch('APP_BUILD', '1')
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['SKIP_INSTALL'] = 'YES'
  s['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  # Deliberately no Flutter/Pods xcconfig: the extension is plain Swift and
  # must not link the Flutter engine.
end

ext.product_reference.name = 'ShareExtension.appex'
ext.product_reference.path = 'ShareExtension.appex'

runner.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end

# Embed into Runner.app/PlugIns
runner.add_dependency(ext)
embed = runner.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
build_file = embed.add_file_reference(ext.product_reference, true)
build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

# Flutter's "Thin Binary" script must run after embedding, otherwise Xcode
# reports a dependency cycle. Move the embed phase before it.
phases = runner.build_phases
thin = phases.find { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
if thin
  phases.delete(embed)
  phases.insert(phases.index(thin), embed)
end

project.save
puts "ShareExtension added (#{bundle_id}.ShareExtension, App Group group.com.homeclip.homeclip)"
