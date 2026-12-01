require "test_helper"

# ISC-1167/1170 (#1185) — LE LEXIQUE ET LE SAVOIR DE TON.
#
# Ce banc protège la promesse D4 : « elle doit parler le langage des
# utilisateurs, ne pas être technique ». Un prompt ne se teste pas ; une
# relecture, si — et c'est elle qui fait la différence entre une intention et
# une garantie.
class NovaBuilderVoiceTest < ActiveSupport::TestCase
  # ── Les phrases propres passent ────────────────────────────────────────────

  PROPRES = [
    "Merci ! Si je comprends bien, le calendrier saute une semaine sur ton téléphone. — Nova",
    "C'est noté. Si je comprends bien, tu voudrais retrouver la liste des présences depuis la fiche de la séance. — Nova",
    "Merci pour le signalement. Que voyais-tu à l'écran au moment où le bouton a disparu ? — Nova",
    "Bien reçu. Si je comprends bien, tu veux pouvoir imprimer la liste des plants. — Nova",
    "Merci ! Je transmets à l'équipe, et je reviens vers toi ici même. — Nova"
  ].freeze

  FAUTIVES = {
    "C'est un souci de l'API, on regarde." => "API",
    "Une PR est en préparation pour ça." => "PR",
    "Turbo ne recharge pas le cadre correctement." => "Turbo",
    "Le job tourne toutes les heures." => "job",
    "La base de données ne garde pas la valeur." => "base de données"
  }.freeze

  test "les phrases écrites en langage utilisateur passent la relecture" do
    PROPRES.each do |phrase|
      assert NovaBuilderVoice.clean?(phrase), "devrait passer : #{phrase} (#{NovaBuilderVoice.offenders(phrase).inspect})"
    end
  end

  test "les phrases techniques sont arrêtées, et le mot fautif est NOMMÉ" do
    FAUTIVES.each do |phrase, mot|
      assert_not NovaBuilderVoice.clean?(phrase), "devrait être arrêtée : #{phrase}"
      assert_includes NovaBuilderVoice.offenders(phrase), mot
    end
  end

  # Nommer le mot n'est pas cosmétique : c'est ce qu'on renvoie au modèle pour
  # qu'il corrige. « Évite le jargon » a déjà échoué au premier tour.
  test "un texte fautif rend TOUS ses mots interdits" do
    fautes = NovaBuilderVoice.offenders("On a déployé un correctif sur l'endpoint de l'API.")
    assert_includes fautes, "endpoint"
    assert_includes fautes, "API"
  end

  test "l'accent ne sauve pas un mot interdit, et la casse non plus" do
    assert_not NovaBuilderVoice.clean?("le controleur ne répond pas")
    assert_not NovaBuilderVoice.clean?("le CONTRÔLEUR ne répond pas")
  end

  # La limite de mot compte : sans elle, « déjà » vaudrait « jà » et la moitié
  # des phrases françaises deviendraient du jargon.
  test "un mot interdit inclus dans un autre mot ne déclenche rien" do
    assert NovaBuilderVoice.clean?("les routes de campagne et les jobards")
    assert NovaBuilderVoice.clean?("la rapidité du service")
  end

  test "le repli est lui-même écrit en langage utilisateur" do
    assert NovaBuilderVoice.clean?(NovaBuilderVoice::FALLBACK)
    assert_includes NovaBuilderVoice::FALLBACK, "Nova"
  end

  # ── Le savoir ──────────────────────────────────────────────────────────────

  test "le savoir de ton est global, actif, et trouvé par son titre" do
    skill = NovaBuilderVoice.ensure_skill!
    assert_nil skill.hub_id, "le ton du produit vaut pour tous les hubs"
    assert skill.enabled?
    assert_equal NovaSkill::SAVOIR, skill.kind
    assert_equal NovaBuilderVoice::SKILL_TITLE, skill.title
    assert skill.usage.present?
  end

  test "le semer deux fois ne crée pas de doublon" do
    3.times { NovaBuilderVoice.ensure_skill! }
    assert_equal 1, NovaSkill.where(title: NovaBuilderVoice::SKILL_TITLE, hub_id: nil).count
  end

  # Le point de l'ISC-1170 : le ton est ÉDITABLE. Corriger la façon dont on
  # parle aux gens ne doit pas demander un déploiement.
  test "modifier le savoir change le prompt, et le semis ne réécrit pas la retouche" do
    skill = NovaBuilderVoice.ensure_skill!
    skill.update!(body: "<div>Parle comme une jardinière pressée.</div>")

    assert_includes NovaBuilderVoice.prompt, "jardinière pressée"
    NovaBuilderVoice.ensure_skill!
    assert_includes NovaBuilderVoice.prompt, "jardinière pressée"
  end

  test "sans savoir en base, le prompt retombe sur le corps de secours plutôt que sur rien" do
    NovaSkill.where(title: NovaBuilderVoice::SKILL_TITLE).destroy_all
    assert_includes NovaBuilderVoice.prompt, "Tutoie"
    assert_includes NovaBuilderVoice.prompt, "120 mots"
  end
end
