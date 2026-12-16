# © 2026 Euntae Studio. All rights reserved.
# Run after `npx cap add ios`: adds the native bridge, URL scheme and widget extension.
require 'xcodeproj'
require 'fileutils'
Dir.chdir(__dir__)

FileUtils.cp('native/MainViewController.swift', 'ios/App/App/')
FileUtils.cp('native/PrivacyInfo.xcprivacy', 'ios/App/App/')
FileUtils.cp('native/group.entitlements', 'ios/App/App/App.entitlements')
FileUtils.mkdir_p('ios/App/Widget')
FileUtils.cp(Dir['native/widget/*'], 'ios/App/Widget/')
FileUtils.cp('native/group.entitlements', 'ios/App/Widget/Widget.entitlements')

sb = 'ios/App/App/Base.lproj/Main.storyboard'
s = File.read(sb)
abort 'storyboard changed' unless s.sub!('customClass="CAPBridgeViewController" customModule="Capacitor"', 'customClass="MainViewController" customModule="App" customModuleProvider="target"')
File.write(sb, s)
# Capacitor 8 builds the window in SceneDelegate and ignores the storyboard's class, so the app's own
# view controller (which registers the Native and WidgetBridge plugins) must be set there too.
# Without this every plugin call failed with "Error loading plugin" (found 2026.12.15 in the simulator log).
sd = 'ios/App/App/SceneDelegate.swift'
if File.exist?(sd)
  d = File.read(sd)
  abort 'SceneDelegate changed' unless d.sub!('CAPBridgeViewController()', 'MainViewController()')
  File.write(sd, d)
end

plist = 'ios/App/App/Info.plist'
info = Xcodeproj::Plist.read_from_path(plist)
info['CFBundleURLTypes'] = [{ 'CFBundleURLSchemes' => ['weighly'] }]
info['UISupportedInterfaceOrientations'] = ['UIInterfaceOrientationPortrait']
info['ITSAppUsesNonExemptEncryption'] = false # no encryption beyond HTTPS: skips the export question in TestFlight
info['NSFaceIDUsageDescription'] = 'Weighly uses Face ID to open the app when App Lock is on.'
info['WeighlyPlusTest'] = '$(WEIGHLY_PLUS_TEST)' # YES only in TestFlight test builds (workflow input plus_test): lets the tester switch Plus on and off
Xcodeproj::Plist.write_to_path(info, plist)

# Launch screen: background colour only, stone on a light phone and graphite on a dark one (Weighly_status.md 4. 시작 화면)
FileUtils.cp('native/LaunchScreen.storyboard', 'ios/App/App/Base.lproj/LaunchScreen.storyboard')
FileUtils.mkdir_p('ios/App/App/Assets.xcassets/LaunchBg.colorset')
FileUtils.cp('native/LaunchBg.json', 'ios/App/App/Assets.xcassets/LaunchBg.colorset/Contents.json')

# Alternate app icons (Weighly Plus: change the app icon), one 1024 image per theme. Sage stays the main icon.
ALT_ICONS = %w[Stone Amber Graphite Forest Mocha]
ALT_ICONS.each do |n|
  dir = "ios/App/App/Assets.xcassets/AppIcon-#{n}.appiconset"
  FileUtils.mkdir_p(dir)
  FileUtils.cp("native/icons/AppIcon-#{n}.png", "#{dir}/icon.png")
  File.write("#{dir}/Contents.json", '{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}')
end

# App icon (sage, 1024×1024, no transparency) replaces Capacitor's placeholder
icons = Dir['ios/App/App/Assets.xcassets/AppIcon.appiconset/*.png']
abort 'app icon set not found' if icons.empty?
icons.each { |f| FileUtils.cp('native/AppIcon-1024.png', f) }

project = Xcodeproj::Project.open('ios/App/App.xcodeproj')
app = project.targets.find { |t| t.name == 'App' }
app_group = project.main_group['App']
app.add_file_references([app_group.new_file('MainViewController.swift')])
# Privacy manifest (UserDefaults via App Group, reason 1C8F.1) bundled as a resource
app.add_resources([app_group.new_file('PrivacyInfo.xcprivacy')])
app.build_configurations.each do |c|
  c.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'App/App.entitlements'
  c.build_settings['TARGETED_DEVICE_FAMILY'] = '1' # iPhone only
  c.build_settings['ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES'] = ALT_ICONS.map { |n| "AppIcon-#{n}" }.join(' ')
  c.build_settings['WEIGHLY_PLUS_TEST'] ||= 'NO'
end

# iOS 17+: the eye button needs App Intents in widgets, and full-bleed layout needs contentMarginsDisabled
widget = project.new_target(:app_extension, 'Widget', :ios, '17.0')
group = project.main_group.new_group('Widget', 'Widget')
widget.add_file_references([group.new_file('WeighlyWidget.swift')])
widget.add_resources([group.new_file('PrivacyInfo.xcprivacy')])
# IBM Plex Sans KR (OFL 1.1) subsets for the widget text, listed in Widget/Info.plist UIAppFonts
widget.add_resources(%w[IBMPlexSansKR-Regular.ttf IBMPlexSansKR-Bold.ttf].map { |f| group.new_file(f) })
widget.build_configurations.each do |c|
  c.build_settings.merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => 'com.euntaestudio.weighly.widget',
    'PRODUCT_NAME' => '$(TARGET_NAME)', 'INFOPLIST_FILE' => 'Widget/Info.plist',
    'CODE_SIGN_ENTITLEMENTS' => 'Widget/Widget.entitlements', 'SWIFT_VERSION' => '5.0',
    'MARKETING_VERSION' => '1.0', 'CURRENT_PROJECT_VERSION' => '1',
    'TARGETED_DEVICE_FAMILY' => '1', 'SKIP_INSTALL' => 'YES')
end
app.add_dependency(widget)
embed = app.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
embed.add_file_reference(widget.product_reference).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
project.save
