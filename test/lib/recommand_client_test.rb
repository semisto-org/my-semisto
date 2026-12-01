require "test_helper"

# 2026-10-27 — le VRAI RecommandClient, sans réseau : le stub de transport rend
# les corps que l'API rendrait.
class RecommandClientTest < ActiveSupport::TestCase
  class HttpStub
    attr_reader :calls

    def initialize(responses = {})
      @responses = responses # "VERB /chemin" → [code, Hash]
      @calls = []
    end

    def call(verb, uri, headers, body)
      @calls << { verb: verb, path: uri.path, query: uri.query, headers: headers, body: body && JSON.parse(body) }
      code, payload = @responses.fetch("#{verb.to_s.upcase} #{uri.path}") { [ 404, { "success" => false } ] }
      [ code, JSON.generate(payload) ]
    end
  end

  def client(stub) = RecommandClient.new(api_key: "key_x", api_secret: "secret_y", company_id: "c_42", http: stub)

  test "la clé et le secret partent en en-tête Basic, jamais dans l'URL" do
    stub = HttpStub.new("GET /api/core/auth/verify" => [ 200, { "success" => true } ])
    assert client(stub).authenticated?

    call = stub.calls.first
    assert_equal "Basic #{Base64.strict_encode64("key_x:secret_y")}", call[:headers]["Authorization"]
    refute_includes call[:path].to_s + call[:query].to_s, "secret_y"
  end

  test "des clés refusées ne lèvent pas : authenticated? dit non" do
    stub = HttpStub.new("GET /api/core/auth/verify" => [ 401, { "success" => false, "errors" => {} } ])
    refute client(stub).authenticated?
  end

  test "l'envoi vise l'entreprise configurée et porte le document en JSON" do
    stub = HttpStub.new("POST /api/v1/c_42/send" => [ 200, { "success" => true, "id" => "doc_1", "deliveryStatus" => "pending" } ])
    response = client(stub).send_document(document_type: "invoice", document: { invoiceNumber: "39" },
                                          recipient: "0208:0123456848", email: { when: "on_peppol_failure", to: [ "a@b.be" ] })

    assert_equal "doc_1", response["id"]
    body = stub.calls.first[:body]
    assert_equal "0208:0123456848", body["recipient"]
    assert_equal "invoice", body["documentType"]
    assert_equal "39", body.dig("document", "invoiceNumber")
    assert_equal [ "a@b.be" ], body.dig("email", "to")
  end

  test "une facture refusée lève avec les messages de validation lisibles" do
    stub = HttpStub.new("POST /api/v1/c_42/generate" => [ 400, { "success" => false, "errors" => { "buyer.vatNumber" => [ "invalide" ] } } ])
    error = assert_raises(RecommandClient::Error) { client(stub).generate(document_type: "invoice", document: {}) }

    assert_equal 400, error.status
    assert_equal [ "buyer.vatNumber : invalide" ], error.details
    refute_includes error.message, "secret_y"
  end

  test "la boîte de réception est filtrée sur l'entreprise, et un document se marque lu" do
    stub = HttpStub.new("GET /api/v1/inbox" => [ 200, { "success" => true, "documents" => [ { "id" => "doc_9" } ] } ],
                        "POST /api/v1/documents/doc_9/mark-as-read" => [ 200, { "success" => true } ])
    c = client(stub)

    assert_equal [ "doc_9" ], c.inbox.map { |d| d["id"] }
    assert_equal "companyId=c_42", stub.calls.first[:query]
    c.mark_as_read("doc_9")
    assert_equal({ "read" => true }, stub.calls.last[:body])
  end

  test "un destinataire inconnu n'est pas une erreur" do
    stub = HttpStub.new("POST /api/v1/verify" => [ 200, { "success" => true, "isValid" => false } ])
    refute client(stub).verify_recipient("0208:0000000097")["isValid"]
  end
end
