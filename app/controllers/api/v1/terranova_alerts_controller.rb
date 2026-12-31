module Api
  module V1
    # Semisto Terranova, server to server: a message was written on a map of a
    # team linked to a hub (`TerranovaLink`). Signed with the digest of the
    # link's key: `X-Terranova-Signature: t=<seconds>,v1=<HMAC-SHA256 of "t.body">`.
    # Answers {taken: [ids]}: whom My Semisto warns, so that Terranova does not.
    class TerranovaAlertsController < ActionController::API
      TOLERANCE = 5.minutes
      BODY_MAX = 200.kilobytes

      rate_limit to: 600, within: 1.minute

      def create
        return head(:content_too_large) if request.content_length.to_i > BODY_MAX

        body = request.body.read
        link = signed_by(body)
        return render(json: { code: "invalid_signature" }, status: :unauthorized) unless link

        event = JSON.parse(body)
        map, message = event.fetch("map"), event.fetch("message")
        side = event["side"] == "client" ? "client" : "team"
        taken = MessagingHub::MapAlert.new(hub: link.hub, map: map, message: message, side: side).deliver(event.fetch("people"))
        render json: { taken: taken }
      rescue JSON::ParserError, KeyError
        head :bad_request
      end

      private

      # One link per hub: a handful to try.
      def signed_by(body)
        at, mark = request.headers["X-Terranova-Signature"].to_s.match(/\At=(\d{1,12}),v1=(\h{64})\z/)&.captures
        return unless at && (Time.current.to_i - at.to_i).abs <= TOLERANCE.to_i

        TerranovaLink.includes(:hub).find { |link| link.signed?(mark, "#{at}.#{body}") }
      end
    end
  end
end
