# © 2026 Euntae Studio. All rights reserved.
# TestFlight workflow only: sign each target by hand with the profiles made by asc.py sign.
# Usage: ruby signing.rb TEAM_ID
require 'xcodeproj'
Dir.chdir(__dir__)
team = ARGV[0] or abort 'team ID missing'
profiles = { 'App' => 'Weighly CI App', 'Widget' => 'Weighly CI Widget' }
project = Xcodeproj::Project.open('ios/App/App.xcodeproj')
profiles.each do |target, profile|
  t = project.targets.find { |x| x.name == target } or abort "target #{target} missing"
  t.build_configurations.each do |c|
    c.build_settings.merge!(
      'CODE_SIGN_STYLE' => 'Manual', 'DEVELOPMENT_TEAM' => team,
      'CODE_SIGN_IDENTITY' => 'Apple Distribution', 'PROVISIONING_PROFILE_SPECIFIER' => profile)
  end
end
project.save
