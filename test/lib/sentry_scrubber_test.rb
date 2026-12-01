# frozen_string_literal: true

require "test_helper"
require "ostruct"

class SentryScrubberTest < ActiveSupport::TestCase
  # #1083 — il y avait ici `parallelize(workers: 1)`. Malgré sa syntaxe de
  # réglage de classe, `parallelize` écrit `Minitest.parallel_executor`, une
  # GLOBALE (activesupport `test_case.rb` l. 125) : ce fichier étant le dernier
  # chargé sur un run complet, il imposait UN SEUL PROCESSUS aux 6 117 tests de
  # la suite — sans rien dire, puisque Rails ne sait annoncer son mode que
  # lorsqu'il a plus d'un worker. Un écran qui ressemble à un blocage, pour une
  # suite plusieurs fois plus lente que nécessaire (mesures dans la PR #1083).
  #
  # Ce banc n'en avait aucun besoin : il exerce `SentryScrubber.call`, une
  # fonction pure sur des OpenStruct, sans état global ni base. Et la
  # parallélisation de Rails se fait par PROCESSUS — chaque worker joue ses
  # tests l'un après l'autre, il n'y a rien à sérialiser ici.

  test "filters sensitive request extra and context data while preserving neutral fields" do
    event = OpenStruct.new(
      request: OpenStruct.new(
        data: {
          "password" => "secret-password",
          "profile" => { "name" => "Ana", "token" => "secret-token" }
        }
      ),
      extra: {
        "secret" => "hidden",
        "public_note" => "kept"
      },
      contexts: {
        "device" => {
          "session_key" => "hidden",
          "kind" => "browser"
        }
      }
    )

    result = SentryScrubber.call(event, {})

    assert_same event, result
    assert_equal "[FILTERED]", event.request.data["password"]
    assert_equal "[FILTERED]", event.request.data.dig("profile", "token")
    assert_equal "Ana", event.request.data.dig("profile", "name")
    assert_equal "[FILTERED]", event.extra["secret"]
    assert_equal "kept", event.extra["public_note"]
    assert_equal "[FILTERED]", event.contexts.dig("device", "session_key")
    assert_equal "browser", event.contexts.dig("device", "kind")
  end

  test "handles partial events without request extra or contexts" do
    event = OpenStruct.new(request: nil, extra: nil, contexts: nil)

    assert_nothing_raised do
      assert_same event, SentryScrubber.call(event, {})
    end
  end
end
