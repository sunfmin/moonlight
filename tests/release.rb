# Exercise release.yml with synthetic binaries and no GitHub credentials.
require 'digest'
require 'fileutils'
require 'open3'
require 'tmpdir'
require 'yaml'

def package_archive(target, package, upload)
  FileUtils.mkdir_p(%w[bin dist])
  FileUtils.cp('../README.md', '.')
  File.write('LICENSE', 'synthetic') if target['os'] == 'windows'
  binary = target['os'] == 'windows' ? 'moonlight.exe' : 'moonlight'
  File.write("bin/#{binary}", target['runner'])
  File.write('dist/main.exe', 'Warren')
  File.write('dist/stray.tar.gz', '')
  File.write('bin/stray', '')

  # Resolve the upload action's input from the actual step output.
  File.write(ENV['GITHUB_OUTPUT'], '')
  script = package.fetch('run').gsub(/\$\{\{ matrix\.(\w+) \}\}/) { target.fetch($1) }
  system('bash', '-eo', 'pipefail', '-c', script, exception: true)
  outputs = File.readlines(ENV['GITHUB_OUTPUT'], chomp: true).map { |line| line.split('=', 2) }.to_h
  path = upload.fetch('path').gsub(/\$\{\{ steps\.(\w+)\.outputs\.(\w+) \}\}/) do
    raise 'unknown step' unless $1 == package['id']
    outputs.fetch($2)
  end
  raise "expected one literal archive path, got #{path}" unless File.file?(path)
  base = "moonlight-0.1.0-#{target['os']}-#{target['arch']}"
  listing = binary.end_with?('.exe') ? %w[unzip -Z1] : %w[tar -tf]
  files, status = Open3.capture2(*listing, path)
  expected = ["#{base}/README.md", "#{base}/#{binary}"]
  expected << "#{base}/LICENSE" if File.exist?('LICENSE')
  members = files.lines.map(&:chomp).reject { |f| f.end_with?('/') }
  raise files unless status.success? && members.sort == expected.sort
  path
end

# The formula's desc: moon.mod's description, refused before any build.
Dir.mktmpdir do |root|
  FileUtils.mkdir_p("#{root}/packaging")
  FileUtils.cp('packaging/release.sh', "#{root}/packaging/release.sh")
  mod = File.read('moon.mod')
  desc = mod[/^description = "(.*)"$/, 1] or raise 'moon.mod has no description'
  run = lambda do |description, *args|
    File.write("#{root}/moon.mod", mod.sub(/^description = ".*"$/, "description = \"#{description}\""))
    Open3.capture2e({ 'PATH' => '/usr/bin:/bin' }, 'sh', "#{root}/packaging/release.sh", *args)
  end
  output, status = run.call(desc, 'desc')
  raise "refused #{desc}: #{output}" unless status.success? && output == "#{desc}\n"
  ['', 'x' * 81, 'Moonlight looks up commands', 'Looks up a binary',
   'Parses a command and prints', 'Looks up commands.'].each do |bad|
    output, status = run.call(bad, 'desc')
    raise "accepted '#{bad}': #{output}" if status.success? || !output.include?('release: refusing desc')
  end
  # The dry run refuses it too, before the toolchain or a build.
  output, status = run.call('The x binary: parses a command', 'dry')
  raise "dry accepted a stock desc: #{output}" if status.success? || !output.include?('release: refusing desc')
  puts "release desc checks passed for '#{desc}'"
  # The formula's agent lines: the skill's description, its one home.
  skill = "#{root}/skills/moonlight/SKILL.md"
  output, status = run.call(desc, 'agent')
  raise "marked a tool without a skill: #{output}" unless status.success? && output.empty?
  FileUtils.mkdir_p(File.dirname(skill))
  FileUtils.cp('skills/moonlight/SKILL.md', skill)
  sentence = YAML.safe_load(File.read(skill, encoding: 'UTF-8')[/\A---\n(.*?)^---$/m, 1]).fetch('description')
  output, status = run.call(desc, 'agent')
  expected = "  # audience: agent\n  # agent-when: #{sentence}\n"
  raise "wrong agent lines: #{output}" unless status.success? && output.b == expected.b
  File.write(skill, "---\ndescription: >\n  Use when a note\n  waits.\nname: x\n---\ndescription: body\n")
  output, status = run.call(desc, 'agent')
  raise "folded: #{output}" unless status.success? && output.end_with?("# agent-when: Use when a note waits.\n")
  limit = 'Use when ' + '屏' * 141
  File.write(skill, "---\ndescription: #{limit}\n---\n")
  output, status = run.call(desc, 'agent')
  raise "refused 150 characters: #{output}" unless status.success? && output.b.include?(limit.b)
  File.write(skill, "---\ndescription: >\n  Use when\n  #{'屏' * 142}\n---\n")
  %w[agent dry].each do |mode|
    output, status = run.call(desc, mode)
    raise "#{mode} accepted 151 characters: #{output}" if status.success? || !output.include?('exceeds 150 characters')
  end
  File.write(skill, "---\ndescription: Reviews screenshots.\n---\n")
  %w[agent dry].each do |mode|
    output, status = run.call(desc, mode)
    raise "#{mode} accepted no 'Use when': #{output}" if status.success? || !output.include?("does not begin with 'Use when'")
  end
end

# Exercise Warren's bundle path without compiling or sweeping real scratch directories.
Dir.mktmpdir do |root|
  %w[packaging/release.sh scripts/version.sh moon.mod].each do |file|
    FileUtils.mkdir_p(File.dirname("#{root}/#{file}"))
    FileUtils.cp(file, "#{root}/#{file}")
  end
  Dir.chdir(root) do
    File.write('scripts/moon-path', "TIDE_CLI_MOON=moon\nTIDE_CLI_MOONC=moonc\n")
    FileUtils.mkdir_p('_build/native/release/build')
    host = '_build/native/release/build/thread_pool.o'
    File.write(host, 'host object')
    File.write('tool', <<~'SH')
      #!/bin/sh
      set -eu
      case ${0##*/} in
      moon) [ "$1" = install ]; mkdir -p "$4"; ln -s "$HOME/tool" "$4/warren" ;;
      warren)
        [ "$*" = "build --bundle --server-entry cmd/main" ]
        echo "${MACOSX_DEPLOYMENT_TARGET:-unset}" > target
        mkdir -p dist
        printf '#!/bin/sh\necho moonlight %s\n' "$RELEASE_VERSION" > dist/main.exe
        chmod +x dist/main.exe ;;
      uname) echo "$SYSTEM" ;;
      find) ;;
      lipo) [ "$SYSTEM" = Darwin ]; echo arm64 ;;
      vtool)
        [ "$*" = "-show-build $OUT/moonlight" ]
        echo "    minos ${MINOS-14.0}"
        echo "      sdk 26.0" ;;
      nm)
        [ "$*" = "-u $OUT/moonlight" ]
        echo _posix_spawn_file_actions_addchdir_np
        case ${FAULT:-} in stale) echo _posix_spawn_file_actions_addchdir ;; nm) exit 1 ;; esac ;;
      esac
    SH
    File.chmod(0755, 'tool')
    %w[moon uname find lipo vtool nm].each { |name| File.symlink('tool', name) }
    run = lambda do |os, mode, out, extra = {}|
      env = { 'HOME' => root, 'TMPDIR' => root, 'PATH' => "#{root}:/usr/bin:/bin",
              'SYSTEM' => os, 'OUT' => out, 'MACOSX_DEPLOYMENT_TARGET' => os == 'Darwin' ? '26.0' : nil }
      args = mode == 'dry' ? [mode, out] : [mode, 'v0.0.1', out]
      Open3.capture2e(env.merge(extra), 'sh', 'packaging/release.sh', *args, unsetenv_others: true)
    end
    %w[build dry binary].each do |mode|
      out = mode == 'dry' ? '_build/packaged' : mode
      output, status = run.call('Darwin', mode, out)
      raise output unless status.success?
      target = File.read('target').strip
      raise "#{mode} passed deployment target #{target} to Warren" unless target == '14.0'
      raise 'lost host build' unless File.read(host) == 'host object'
      output, status = run.call('Darwin', mode, 'rejected', 'FAULT' => 'stale')
      raise output if status.success? || !output.include?('_posix_spawn_file_actions_addchdir')
      next if mode == 'binary'
      formula = File.read("#{out}/moonlight.rb")
      raise formula unless formula.include?("depends_on arch: :arm64\n  depends_on macos: :sonoma")
    end
    ['26.0', '13.0', ''].each do |minos|
      output, status = run.call('Darwin', 'build', 'rejected', 'MINOS' => minos)
      raise output if status.success? || !output.include?("minos '#{minos}', expected 14.0")
    end
    output, status = run.call('Darwin', 'build', 'rejected', 'FAULT' => 'nm')
    raise output if status.success? || File.exist?('rejected/moonlight.rb')
    { 'Linux' => 'moonlight', 'MINGW64_NT' => 'moonlight.exe' }.each do |os, name|
      output, status = run.call(os, 'binary', os)
      raise output unless status.success? && File.read('target').strip == 'unset' && File.executable?("#{os}/#{name}")
    end
    puts 'release bundle checks passed for macOS 14, Linux and Windows'
  end
end

jobs = YAML.load_file('.github/workflows/release.yml').fetch('jobs')
build = jobs.fetch('build')
publish = jobs.fetch('publish')
raise 'PR could publish' unless publish['if'] == "github.event_name != 'pull_request'"
package = build['steps'].find { |s| s['name'] == 'Package' }
upload = build['steps'].find { |s| s['uses'].to_s.start_with?('actions/upload-artifact@') }.fetch('with')
download = publish['steps'].find { |s| s['uses'].to_s.start_with?('actions/download-artifact@') }.fetch('with')
raise 'incomplete handoff' unless download['merge-multiple'] && upload['if-no-files-found'] == 'error'
merged = download.fetch('path')
release = publish['steps'].last.fetch('run')
archives = %w[
  moonlight-0.1.0-linux-arm64.tar.gz
  moonlight-0.1.0-linux-x86_64.tar.gz
  moonlight-0.1.0-windows-x86_64.zip
]

Dir.mktmpdir do |root|
  %w[packaging/release.sh scripts/moon-path moon.mod README.md].each do |file|
    FileUtils.mkdir_p(File.dirname("#{root}/#{file}"))
    FileUtils.cp(file, "#{root}/#{file}")
  end
  Dir.chdir(root) do
    ENV.replace('HOME' => root, 'PATH' => "#{root}:/usr/bin:/bin:/sbin",
                'TAG' => 'v0.1.0', 'NAME' => 'moonlight', 'VERSION' => '0.1.0',
                'GITHUB_OUTPUT' => "#{root}/output")
    File.write('gh', <<~'SH')
      #!/bin/sh
      echo "$@" >> "$HOME/calls"
      if [ "$2" = view ]; then test -f "$HOME/existing"; fi
    SH
    # macOS gate equivalents for the Windows zip writer and Linux hasher.
    File.write('7z', "#!/bin/sh\nexec zip -qr \"$4\" \"$5\"\n")
    File.write('sha256sum', <<~'SH')
      #!/bin/sh
      touch "$HOME/hashed"
      exec shasum -a 256 "$@"
    SH
    FileUtils.chmod(0755, %w[gh 7z sha256sum])
    Dir.mkdir(merged)
    build['strategy']['matrix']['include'].each do |target|
      Dir.mkdir(target['runner'])
      Dir.chdir(target['runner']) do
        path = package_archive(target, package, upload)
        FileUtils.cp(path, "../#{merged}")
      end
    end
    raise Dir.children(merged).inspect unless Dir.children(merged).sort == archives
    sums = "#{merged}/SHA256SUMS"
    %w[create upload].each do |operation|
      File.write('existing', '') if operation == 'upload'
      output, status = Open3.capture2e('bash', '-e', '-c', release)
      raise output unless status.success?
      expected = archives.map { |f| "#{Digest::SHA256.file("#{merged}/#{f}")}  #{f}" }
      raise File.read(sums) unless File.readlines(sums, chomp: true).sort == expected.sort
      calls = File.readlines('calls', chomp: true)
      assets = calls.fetch(1).split(' -- ').last.split.sort
      raise calls.inspect unless calls.map { |c| c.split[1] } == ['view', operation, 'edit'] &&
                                 assets == ['SHA256SUMS', *archives] &&
                                 calls.last.include?('--verify-tag') &&
                                 (operation == 'upload' || calls[1].include?('--verify-tag'))
      File.delete('calls', 'hashed', sums)
    end

    FileUtils.mv(merged, 'valid')
    linux = archives.take(2)
    [linux, linux + ['main.exe'], archives + ['main.exe'], archives + ['.hidden'],
     linux + ['moonlight-0.2.0-windows-x86_64.zip'],
     linux + ['moonlight-0.1.0-windows-arm64.zip']].each do |names|
      Dir.mkdir(merged)
      names.each { |name| File.write("#{merged}/#{name}", 'synthetic') }
      output, status = Open3.capture2e('bash', '-e', '-c', release)
      if status.success? || File.exist?('calls') || File.exist?('hashed') || File.exist?(sums)
        raise "accepted #{names}: #{output}"
      end
      FileUtils.rm_r(merged)
    end
    puts "release archive checks passed for #{archives.join(', ')}"
  end
end
