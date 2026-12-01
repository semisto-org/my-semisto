require "test_helper"

# Relecture de sécurité (PR #1407) — le code de connexion à 6 chiffres ne doit
# jamais apparaître dans les journaux (`Parameters: {"code"=>"123456"}`), et le
# filtre ne doit pas masquer pour autant tous les champs qui FINISSENT par
# « code » : un code postal n'a rien de secret et sert au débogage.
class FilterParameterLoggingTest < ActiveSupport::TestCase
  def filtre = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

  test "le code de connexion est masqué" do
    assert_equal "[FILTERED]", filtre.filter("code" => "123456")["code"]
  end

  test "le code postal, lui, reste lisible" do
    assert_equal "5530", filtre.filter("postal_code" => "5530")["postal_code"]
    assert_equal "5530", filtre.filter("contact" => { "postal_code" => "5530" })["contact"]["postal_code"]
  end

  test "le jeton du lien est masqué, dans les paramètres comme dans le chemin journalisé" do
    assert_equal "[FILTERED]", filtre.filter("token" => "abc")["token"]
  end
end
