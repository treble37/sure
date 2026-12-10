require "minitest/autorun"
require "tmpdir"
require "stringio"
load File.expand_path("../../bin/self-host-setup", __dir__)

class SelfHostSetupTest < Minitest::Test
  def test_creates_private_configuration_and_companion_script_in_chosen_directory
    Dir.mktmpdir do |root|
      target = File.join(root, "Sure installation")
      setup = SelfHostSetup.new
      setup.prepare(target, port: 3456, tag: "stable", backups: true)

      env = File.read(File.join(target, ".env"))
      assert_match(/^PORT=3456$/, env)
      assert_match(/^SECRET_KEY_BASE=[0-9a-f]{128}$/, env)
      assert_match(/^ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=[0-9a-f]{64}$/, env)
      assert_equal 0o600, File.stat(File.join(target, ".env")).mode & 0o777
      assert_equal 0o700, File.stat(target).mode & 0o777
      assert_includes env, "COMPOSE_PROFILES=backup"
      assert_includes File.read(File.join(target, "compose.yml")), '"127.0.0.1:${PORT:-3000}:3000"'
      assert File.file?(File.join(target, "bin/db-version-check.sh"))
    end
  end

  def test_refuses_existing_installation_without_changing_its_secrets
    Dir.mktmpdir do |target|
      env = File.join(target, ".env")
      File.write(env, "SECRET_KEY_BASE=keep-me\n")
      assert_raises(ArgumentError) do
        SelfHostSetup.new.prepare(target, port: 3000, tag: "stable", backups: false)
      end
      assert_equal "SECRET_KEY_BASE=keep-me\n", File.read(env)
      refute File.exist?(File.join(target, "compose.yml"))
    end
  end

  def test_refuses_a_symlink_destination
    Dir.mktmpdir do |root|
      destination = File.join(root, "destination")
      Dir.mkdir(destination)
      link = File.join(root, "link")
      File.symlink(destination, link)
      assert_raises(ArgumentError) do
        SelfHostSetup.new.prepare(link, port: 3000, tag: "stable", backups: false)
      end
      assert_empty Dir.children(destination)
    end
  end

  def test_rejects_invalid_ports_and_image_tags_before_writing
    Dir.mktmpdir do |root|
      [ [ 0, "stable" ], [ 65536, "stable" ], [ 3000, "bad\nTAG=value" ] ].each do |port, tag|
        target = File.join(root, "install")
        assert_raises(ArgumentError) do
          SelfHostSetup.new.prepare(target, port: port, tag: tag, backups: false)
        end
        refute File.exist?(target)
      end
    end
  end

  def test_separate_installations_get_different_keys_and_compose_projects
    Dir.mktmpdir do |root|
      environments = %w[first second].map do |name|
        target = File.join(root, name)
        SelfHostSetup.new.prepare(target, port: 3000, tag: "stable", backups: false)
        File.read(File.join(target, ".env"))
      end
      %w[SECRET_KEY_BASE POSTGRES_PASSWORD COMPOSE_PROJECT_NAME].each do |key|
        values = environments.map { |env| env.lines.find { |line| line.start_with?("#{key}=") } }
        refute_equal(*values)
      end
      refute_includes environments.first, "COMPOSE_PROFILES=backup"
    end
  end

  def test_interactive_configuration_only_flow_does_not_start_docker
    Dir.mktmpdir do |root|
      target = File.join(root, "chosen directory")
      output = StringIO.new
      input = StringIO.new("#{target}\n43219\n\nn\ny\nn\n")
      setup = SelfHostSetup.new(input: input, output: output)
      setup.define_singleton_method(:system) { |*| flunk "Docker must not run without consent" }
      setup.run

      assert File.file?(File.join(target, ".env"))
      assert_equal "SURE_IMAGE_TAG=latest\n", File.readlines(File.join(target, ".env")).find { |line| line.start_with?("SURE_IMAGE_TAG=") }
      assert_includes output.string, "http://localhost:43219"
      refute_match(/SECRET_KEY_BASE=[0-9a-f]/, output.string)
    end
  end

  def test_declining_configuration_leaves_destination_untouched
    Dir.mktmpdir do |root|
      target = File.join(root, "cancelled")
      input = StringIO.new("#{target}\n43219\nstable\ny\nn\n")
      SelfHostSetup.new(input: input, output: StringIO.new).run
      refute File.exist?(target)
    end
  end

  def test_missing_docker_keeps_generated_configuration_for_manual_start
    Dir.mktmpdir do |root|
      target = File.join(root, "docker unavailable")
      input = StringIO.new("#{target}\n43219\nstable\ny\ny\ny\n")
      setup = SelfHostSetup.new(input: input, output: StringIO.new)
      setup.define_singleton_method(:system) { |*| false }
      error = assert_raises(RuntimeError) { setup.run }
      assert_includes error.message, "Docker with Compose v2"
      assert File.file?(File.join(target, ".env"))
    end
  end

  def test_missing_image_manifest_keeps_secrets_and_does_not_pull_or_start
    Dir.mktmpdir do |root|
      target = File.join(root, "missing tag")
      input = StringIO.new("#{target}\n43219\nmissing-tag\ny\ny\ny\n")
      setup = SelfHostSetup.new(input: input, output: StringIO.new)
      setup.define_singleton_method(:system) do |*args, **_options|
        args[0, 3] != [ "docker", "manifest", "inspect" ]
      end
      setup.define_singleton_method(:compose) { |*| raise "Must not pull or start an unavailable image" }

      error = assert_raises(RuntimeError) { setup.run }
      assert_includes error.message, "ghcr.io/we-promise/sure:missing-tag"
      assert_includes error.message, "SURE_IMAGE_TAG"
      assert_includes File.read(File.join(target, ".env")), "SURE_IMAGE_TAG=missing-tag\n"
    end
  end

  def test_busy_port_is_rejected_without_writing_configuration
    TCPServer.open("127.0.0.1", 0) do |server|
      Dir.mktmpdir do |root|
        target = File.join(root, "busy port")
        input = StringIO.new("#{target}\n#{server.addr[1]}\nstable\ny\n")
        assert_raises(ArgumentError) do
          SelfHostSetup.new(input: input, output: StringIO.new).run
        end
        refute File.exist?(target)
      end
    end
  end
end
