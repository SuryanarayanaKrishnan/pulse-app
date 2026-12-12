#!/usr/bin/env ruby
# Adds the PulseWidget WidgetKit extension to ios/Runner.xcodeproj.
# Safe to run again: it does nothing when the target already exists.
#   gem install xcodeproj && ruby tool/add_ios_widget.rb
require 'xcodeproj'

root = File.expand_path('..', __dir__)
project_path = File.join(root, 'ios', 'Runner.xcodeproj')
project = Xcodeproj::Project.open(project_path)
runner = project.targets.find { |t| t.name == 'Runner' } or abort 'no Runner target'

# The app's own files: the channel handler and the App Group entitlement.
runner_group = project.main_group['Runner']
unless runner_group.files.any? { |f| f.path == 'HomeWidgetPlugin.swift' }
  ref = runner_group.new_reference('HomeWidgetPlugin.swift')
  runner.source_build_phase.add_file_reference(ref)
end
unless runner_group.files.any? { |f| f.path == 'Runner.entitlements' }
  runner_group.new_reference('Runner.entitlements')
end
runner.build_configurations.each do |c|
  c.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end

if project.targets.any? { |t| t.name == 'PulseWidget' }
  project.save
  puts 'PulseWidget already present'
  exit
end

widget = project.new_target(:app_extension, 'PulseWidget', :ios, '16.0', nil, :swift)
group = project.main_group.new_group('PulseWidget', 'PulseWidget')
widget.add_file_references([group.new_reference('PulseWidget.swift')])
group.new_reference('Info.plist')
group.new_reference('PulseWidget.entitlements')
%w[WidgetKit SwiftUI].each do |fw|
  widget.add_system_framework(fw)
end

widget.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.pulse.pulse.PulseWidget'
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = 'PulseWidget/Info.plist'
  s['CODE_SIGN_ENTITLEMENTS'] = 'PulseWidget/PulseWidget.entitlements'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '16.0'
  s['SWIFT_VERSION'] = '5.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['SKIP_INSTALL'] = 'YES'
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['ASSETCATALOG_COMPILER_WIDGET_BACKGROUND_COLOR_NAME'] = ''
end
# Flutter's build name and number, without the app's pods.
xcconfig = group.new_reference('Widget.xcconfig')
widget.build_configurations.each { |c| c.base_configuration_reference = xcconfig }

runner.add_dependency(widget)
embed = runner.new_copy_files_build_phase('Embed Foundation Extensions')
embed.dst_subfolder_spec = '13' # PlugIns
bf = embed.add_file_reference(widget.product_reference, true)
bf.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

# Flutter's "Thin Binary" script must run after the extension is embedded,
# or Xcode reports a dependency cycle.
phases = runner.build_phases
thin = phases.find { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
if thin
  phases.delete(embed)
  phases.insert(phases.index(thin), embed)
end

project.save
puts 'PulseWidget added'
