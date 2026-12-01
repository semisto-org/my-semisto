# ISC-1492 — le client de Jev, le modèle « System One » de TypeSafe : on lui
# envoie un état (du texte) et des questions typées (choice / noul / score), il
# rend des réponses typées avec leurs probabilités. Il ne génère rien : ce qu'il
# « sait » d'une plante, il le lit dans l'état qu'on lui donne.
#
# Contrat : POST https://api.typesafe.ai/v1/systemone (docs.typesafe.ai/api).
# Une seule requête porte toutes les questions sur un même état — elles tournent
# en parallèle, et l'état n'est facturé qu'une fois.
module TypeSafe
  class Client
    ENDPOINT = URI("https://api.typesafe.ai/v1/systemone").freeze
    MODEL = "jev-latest"
    # 429 (débit) et 529 (surcharge) sont documentés comme « réessayer plus tard ».
    RETRYABLE = %w[429 500 502 503 529].freeze
    ATTEMPTS = 3

    def self.configured? = ENV["TYPESAFE_API_KEY"].present?

    def initialize(api_key: ENV["TYPESAFE_API_KEY"], sleeper: ->(s) { sleep(s) })
      raise MissingKey, "TYPESAFE_API_KEY absente" if api_key.blank?

      @api_key = api_key
      @sleeper = sleeper
    end

    # → { "answers" => { id => {...} }, "usage" => {...} }
    def ask(state:, questions:)
      body = JSON.generate(model: MODEL, state: state, questions: questions)
      ATTEMPTS.times do |attempt|
        response = post(body)
        return JSON.parse(response.body) if response.code == "200"
        unless RETRYABLE.include?(response.code) && attempt < ATTEMPTS - 1
          raise Error, "TypeSafe #{response.code} : #{response.body.to_s[0, 200]}"
        end

        @sleeper.call(2**(attempt + 1))
      end
    end

    private

    def post(body)
      request = Net::HTTP::Post.new(ENDPOINT, "Authorization" => "Bearer #{@api_key}",
                                              "Content-Type" => "application/json")
      request.body = body
      Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, use_ssl: true, open_timeout: 10, read_timeout: 90) do |http|
        http.request(request)
      end
    rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED => e
      raise Error, "TypeSafe injoignable : #{e.class}"
    end
  end
end
