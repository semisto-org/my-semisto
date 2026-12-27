# A fake Semisto Terranova: what it was asked, and what it answers by path.
class FakeTerranova
  attr_reader :requests
  attr_accessor :down

  def initialize(answers = {})
    @answers = answers
    @requests = []
  end

  def answer(path, body, status: 200) = @answers[path] = [ status, body.deep_stringify_keys ]

  def get(path, headers) = receive("GET", path, headers)
  def post(path, headers) = receive("POST", path, headers)

  private

  def receive(verb, path, headers)
    raise Terranova::Error.new("unreachable") if down

    @requests << { verb: verb, path: path, key: headers["authorization"], emails: headers["x-member-emails"] }
    @answers.fetch(path) { [ 404, { "code" => "not_found" } ] }
  end
end
