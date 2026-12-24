module Mailboxes
  # The one request that leaves a list (RFC 8058). The address comes out of an
  # email, so out of anyone's hands: only a public server is asked, over HTTPS,
  # at the very IP address that was checked, and its redirections are not followed.
  class OneClick
    TIMEOUT = 10
    PRIVATE = %w[0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.168.0.0/16 198.18.0.0/15 224.0.0.0/3
                 ::/127 64:ff9b::/96 fc00::/7 fe80::/10 ff00::/8].map { |range| IPAddr.new(range) }.freeze

    # Replaced by a double in tests.
    mattr_accessor :resolver, default: ->(host) { Addrinfo.getaddrinfo(host, 443, nil, :STREAM).map(&:ip_address).uniq }

    def self.public?(address)
      ip = IPAddr.new(address.to_s.sub(/%.*\z/, ""))
      ip = ip.native if ip.ipv4_mapped?
      PRIVATE.none? { |range| range.family == ip.family && range.include?(ip) }
    rescue IPAddr::Error
      false
    end

    def self.ask(uri, address)
      http = Net::HTTP.new(uri.hostname, uri.port)
      http.ipaddr = address
      http.use_ssl = true
      http.open_timeout = http.read_timeout = http.write_timeout = TIMEOUT
      request = Net::HTTP::Post.new(uri)
      request.set_form_data("List-Unsubscribe" => "One-Click")
      # What the server says beyond yes or no does not interest us.
      http.start { |connection| connection.request(request) { |response| break response } }
    end

    def initialize(url)
      @url = url.to_s
    end

    # Whether the sender said yes.
    def call
      uri = URI.parse(@url)
      return false unless uri.is_a?(URI::HTTPS) && uri.port == 443 && uri.host.present? && uri.userinfo.nil?

      addresses = resolver.call(uri.hostname)
      return false if addresses.empty? || !addresses.all? { |a| self.class.public?(a) }

      self.class.ask(uri, addresses.first).is_a?(Net::HTTPSuccess)
    rescue URI::InvalidURIError, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, EOFError, Net::ProtocolError
      false
    end
  end
end
