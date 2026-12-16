class ClickhouseServer < Formula
  desc "Service wrapper for ClickHouse column-oriented database"
  homepage "https://github.com/pavsap/homebrew-clickhouse"
  url "https://github.com/pavsap/homebrew-clickhouse.git",
      tag:      "v1.3",
      revision: "13ba2a6c7abe07b1d663bccbaca7f2fb1b7a2170"
  license "Apache-2.0"

  depends_on :macos

  def install
    unless which("clickhouse")
      opoo <<~EOS
        No `clickhouse` binary found on PATH.
        This formula provides configuration and a `brew services` wrapper only;
        the ClickHouse binary is installed separately. See `brew info #{name}`.
      EOS
    end

    # Resolve the binary at runtime rather than install time
    (bin/"clickhouse-server").write <<~EOS
      #!/bin/bash
      set -euo pipefail

      config="${CLICKHOUSE_CONFIG:-#{etc}/clickhouse-server/config.xml}"

      if [[ -n "${CLICKHOUSE_BINARY:-}" ]]; then
        binary="${CLICKHOUSE_BINARY}"
      elif ! binary="$(command -v clickhouse)"; then
        echo "clickhouse binary not found on PATH." >&2
        echo "Install ClickHouse, or set CLICKHOUSE_BINARY to its path." >&2
        exit 1
      fi

      exec "${binary}" server --config-file="${config}" "$@"
    EOS
    (bin/"clickhouse-server").chmod 0555

    # Create standard clickhouse directories
    (etc/"clickhouse-server").mkpath
    (var/"lib/clickhouse").mkpath
    (var/"run/clickhouse-server").mkpath
    (var/"log/clickhouse-server").mkpath

    # Install configs if not exist
    unless File.exist?(etc/"clickhouse-server/config.xml")
      (etc/"clickhouse-server/config.xml").write <<~EOS
        <?xml version="1.0"?>
        <clickhouse>
            <logger>
                <level>information</level>
                <log>#{var}/log/clickhouse-server/clickhouse-server.log</log>
                <errorlog>#{var}/log/clickhouse-server/clickhouse-server.err.log</errorlog>
            </logger>

            <http_port>8123</http_port>
            <tcp_port>9000</tcp_port>
            <interserver_http_port>9009</interserver_http_port>

            <path>#{var}/lib/clickhouse/</path>
            <tmp_path>#{var}/lib/clickhouse/tmp/</tmp_path>
            <user_files_path>#{var}/lib/clickhouse/user_files/</user_files_path>
            <format_schema_path>#{var}/lib/clickhouse/format_schemas/</format_schema_path>

            <user_directories>
                <users_xml>
                    <path>#{etc}/clickhouse-server/users.xml</path>
                </users_xml>
            </user_directories>

            <mark_cache_size>5368709120</mark_cache_size>
            <max_concurrent_queries>100</max_concurrent_queries>
        </clickhouse>
      EOS

      (etc/"clickhouse-server/users.xml").write <<~EOS
        <?xml version="1.0"?>
        <clickhouse>
            <users>
                <default>
                    <password></password>
                    <networks>
                        <ip>::1</ip>
                        <ip>127.0.0.1</ip>
                    </networks>
                    <profile>default</profile>
                    <quota>default</quota>
                </default>
            </users>

            <profiles>
                <default>
                    <max_memory_usage>10000000000</max_memory_usage>
                    <use_uncompressed_cache>0</use_uncompressed_cache>
                    <load_balancing>random</load_balancing>
                    <max_partitions_per_insert_block>100</max_partitions_per_insert_block>
                </default>
            </profiles>

            <quotas>
                <default>
                    <interval>
                        <duration>3600</duration>
                        <queries>0</queries>
                        <errors>0</errors>
                        <result_rows>0</result_rows>
                        <read_rows>0</read_rows>
                        <execution_time>0</execution_time>
                    </interval>
                </default>
            </quotas>
        </clickhouse>
      EOS
    end
  end

  post_install_steps do
    mkdir_p "lib/clickhouse/data", base: :var
    mkdir_p "lib/clickhouse/tmp", base: :var
    mkdir_p "lib/clickhouse/user_files", base: :var
    mkdir_p "lib/clickhouse/format_schemas", base: :var

    set_permissions %w[lib/clickhouse log/clickhouse-server run/clickhouse-server],
                    "0750", base: :var, recursive: false
  end

  def caveats
    <<~EOS
      This formula provides configuration and a `brew services` wrapper only.
      Install the ClickHouse binary separately, either with the cask:
        brew install --cask clickhouse
      or with the official installer, then move the resulting binary
      somewhere on your PATH:
        curl https://clickhouse.com/ | sh

      `clickhouse-server` resolves the binary from PATH at runtime. Override
      that, or the config it loads, with:
        CLICKHOUSE_BINARY=/path/to/clickhouse
        CLICKHOUSE_CONFIG=/path/to/config.xml

      Configuration files are not overwritten on upgrade.

      Default credentials:
        User: default
        Password: (empty - change this for production!)

      Useful commands:
        brew services start clickhouse-server
        clickhouse client
        open http://localhost:8123/play (web interface)

      Config location: #{etc}/clickhouse-server/
      Data location: #{var}/lib/clickhouse/
    EOS
  end

  service do
    run [opt_bin/"clickhouse-server"]
    environment_variables PATH: std_service_path_env
    keep_alive true
    working_dir var/"lib/clickhouse"
    log_path var/"log/clickhouse-server/clickhouse.log"
    error_log_path var/"log/clickhouse-server/clickhouse.err.log"
  end

  test do
    assert_predicate bin/"clickhouse-server", :executable?

    assert_path_exists etc/"clickhouse-server/config.xml"
    assert_path_exists etc/"clickhouse-server/users.xml"
    assert_path_exists var/"lib/clickhouse/data"
    assert_path_exists var/"log/clickhouse-server"

    # The wrapper must fail cleanly when no binary can be resolved
    output = shell_output("PATH=/usr/bin:/bin #{bin}/clickhouse-server 2>&1", 1)
    assert_match "clickhouse binary not found on PATH", output

    # The binary is installed separately, so only exercise it when present
    return unless which("clickhouse")

    assert_equal "1\n", shell_output("clickhouse local --query 'SELECT 1'")
  end
end
