require "test_helper"

# Against a real server, as WebMock hands over answers without reading them
# from a connection.
class WebsiteLogo::PublicClientTransferTest < ActiveSupport::TestCase
  ENDLESS = 64.megabytes
  # What the systems on both ends may buffer without anyone reading it
  MAX_BUFFERED = 16.megabytes

  setup do
    WebMock.disable!
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @sent = 0
    @requested = []
  end

  teardown do
    @server.close
    @thread&.kill&.join
    WebMock.enable!
  end

  [ 404, 500 ].each do |status|
    test "leaves the endless body of a #{status} unread" do
      serve { |socket| pour(socket, "HTTP/1.1 #{status} X\r\nContent-Length: #{ENDLESS}\r\n\r\n") }

      assert_nil client.get(url("/"))
      assert_operator sent, :<, MAX_BUFFERED
    end
  end

  test "follows a redirect without reading its endless body" do
    serve do |socket, path|
      if path == "/"
        pour(socket, "HTTP/1.1 302 Found\r\nLocation: /next\r\n\r\n")
      else
        socket.write("HTTP/1.1 200 OK\r\nContent-Length: 5\r\nConnection: close\r\n\r\nhello")
      end
    end

    assert_equal "hello", client.get(url("/"))
    assert_operator sent, :<, MAX_BUFFERED
  end

  test "stops reading an endless page, and an endless head" do
    serve { |socket, path| pour(socket, path == "/page" ? "HTTP/1.1 200 OK\r\n\r\n" : "HTTP/1.1 200 OK\r\nX-Long: ") }

    %w[/page /head].each do |path|
      @sent = 0
      assert_nil client.get(url(path), max_bytes: 100.kilobytes)
      assert_operator sent, :<, MAX_BUFFERED, path
    end
  end

  test "stops reading endless header lines" do
    serve { |socket| pour(socket, "HTTP/1.1 200 OK\r\n", chunk: "X-Line: 1\r\n" * 6_000) }

    assert_nil client.get(url("/"), max_bytes: 100.kilobytes)
    assert_operator sent, :<, MAX_BUFFERED
  end

  test "never inflates an answer" do
    bomb = ActiveSupport::Gzip.compress("\x00" * ENDLESS)
    serve do |socket|
      socket.write("HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nContent-Length: #{bomb.bytesize}\r\nConnection: close\r\n\r\n", bomb)
    end

    assert_equal bomb.bytesize, client.get(url("/")).bytesize
  end

  test "all requests share one time limit, however slowly the site sends" do
    serve do |socket, path|
      if path == "/drip"
        socket.write("HTTP/1.1 200 OK\r\n\r\n")
        loop { socket.write("x") && sleep(0.05) }
      else
        sleep 0.4
        socket.write("HTTP/1.1 302 Found\r\nLocation: /drip\r\nConnection: close\r\n\r\n")
      end
    end
    hurried = client(time_limit: 1)

    started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    assert_nil hurried.get(url("/"))
    assert_in_delta 1, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at, 0.5
    assert_equal %w[/ /drip], @requested

    assert_nil hurried.get(url("/icon.png"))
    assert_equal %w[/ /drip], @requested
  end

  private
    def client(**options)
      WebsiteLogo::PublicClient.new(**options).tap { |client| client.stubs(public_address: "127.0.0.1", allowed?: true) }
    end

    def url(path) = "http://shop.example:#{@port}#{path}"

    def serve
      @thread = Thread.new do
        loop do
          socket = @server.accept
          path = socket.gets.split[1]
          @requested << path
          nil until socket.gets.strip.empty?
          yield socket, path
        rescue Errno::EPIPE, Errno::ECONNRESET
          # The client hung up
        rescue IOError
          break
        ensure
          socket&.close
        end
      end
    end

    def pour(socket, head, chunk: "x" * 64.kilobytes)
      socket.write(head)
      while @sent < ENDLESS
        socket.write(chunk)
        @sent += chunk.bytesize
      end
    end

    # Once the server has noticed that the client hung up
    def sent
      sleep 0.1
      @sent
    end
end
