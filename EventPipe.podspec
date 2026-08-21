Pod::Spec.new do |s|
  s.name             = 'EventPipe'
  s.version          = '0.1.0'
  s.summary          = 'A lightweight analytics event queue for iOS.'
  s.description      = <<-DESC
    EventPipe buffers analytics events in memory, flushes them in batches on
    size or time thresholds, persists unsent events to disk across app
    termination, and retries with exponential backoff — behind a
    three-symbol public API.
  DESC
  s.homepage         = 'https://github.com/nimish-khandelwal/EventPipe'
  s.license          = { :type => 'MIT', :file => 'LICENSE' }
  s.author           = { 'Nimish Khandelwal' => 'nimishkhandelwal2503@gmail.com' }
  s.source           = { :git => 'https://github.com/nimish-khandelwal/EventPipe.git', :tag => "v#{s.version}" }

  s.ios.deployment_target  = '15.0'
  s.osx.deployment_target  = '12.0'
  s.swift_version          = '5.9'

  s.source_files = 'Sources/EventPipeKit/**/*.swift'
  s.module_name    = 'EventPipeKit'
  s.frameworks   = 'Foundation'
end
