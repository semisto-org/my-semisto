require "test_helper"

# 2026-10-24 — l'envoi par le Gmail de formations@ : jeton à part, secrets jamais
# recopiés dans un message d'erreur, refus traduits en geste à refaire.
class GmailAcademyTest < ActiveSupport::TestCase
  class Refus
    def post_form(_url, _params) = raise(GoogleMeet::ApiError.new("400 Token 1//secret-refresh expired", code: "invalid_grant"))
  end

  setup do
    @env = %w[GOOGLE_MEET_CLIENT_ID GOOGLE_MEET_CLIENT_SECRET GMAIL_ACADEMY_REFRESH_TOKEN].index_with { |k| ENV[k] }
    GmailAcademy.reset_token!
  end

  teardown do
    @env.each { |k, v| ENV[k] = v }
    GmailAcademy.transport = nil
    GmailAcademy.reset_token!
  end

  test "sans jeton de formations@, Gmail n'est pas disponible et nomme ce qui manque" do
    ENV["GOOGLE_MEET_CLIENT_ID"] = "id"
    ENV["GOOGLE_MEET_CLIENT_SECRET"] = "secret"
    ENV["GMAIL_ACADEMY_REFRESH_TOKEN"] = nil
    assert_not GmailAcademy::Config.available?
    assert_equal [ "jeton de formations@ (GMAIL_ACADEMY_REFRESH_TOKEN)" ], GmailAcademy::Config.missing
    assert_raises(GmailAcademy::NotConfigured) { GmailAcademy.deliver!(Mail.new(to: "a@example.com")) }
  end

  test "un jeton révoqué dit le geste à refaire, et ne recopie jamais le secret" do
    ENV["GOOGLE_MEET_CLIENT_ID"] = "id"
    ENV["GOOGLE_MEET_CLIENT_SECRET"] = "secret"
    ENV["GMAIL_ACADEMY_REFRESH_TOKEN"] = "1//secret-refresh"
    GmailAcademy.transport = Refus.new

    erreur = assert_raises(GmailAcademy::ApiError) { GmailAcademy.deliver!(Mail.new(to: "a@example.com", body: "x")) }
    assert_equal "invalid_grant", erreur.code
    assert_includes erreur.message, "Plans/GmailAcademy.md"
    assert_not_includes erreur.message, "1//secret-refresh"
  end
end
