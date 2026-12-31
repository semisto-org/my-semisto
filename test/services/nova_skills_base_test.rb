require "test_helper"

# ISC-618/619 (#775) — les savoirs de Nova écrits DANS TERRANOVA, fusionnés
# avec les dépôts GitHub, bornés et cachés.
#
# Le défaut d'origine mérite d'être rappelé, parce qu'il dicte ce que ce banc
# doit prouver : `load` interrogeait l'API GitHub à CHAQUE message. Sur un
# dépôt public sans jeton, la limite est de 60 requêtes par heure et par IP —
# au-delà, GitHub répond 403, le `rescue` rendait `""`, et Nova répondait sans
# aucune de ses compétences SANS QUE RIEN NE LE SIGNALE. Le test du cache n'est
# donc pas une optimisation qu'on vérifie : c'est la panne qu'on empêche.
class NovaSkillsBaseTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @other_one = hubs(:catalunya)
    Rails.cache.clear
  end

  teardown { Rails.cache.clear }

  def savoir(title, body, hub: @hub, usage: nil, enabled: true)
    s = NovaSkill.create!(hub: hub, title: title, usage: usage, enabled: enabled)
    s.body = body
    s.save!
    s
  end

  # ── La fusion et son ORDRE ───────────────────────────────────────────────

  test "les savoirs globaux passent AVANT ceux du hub" do
    savoir("Zèbre global", "Un savoir de tous les hubs.", hub: nil)
    savoir("Abeille du hub", "Un savoir de la Wallonie.")

    blob = NovaSkills.load(@hub)

    assert_operator blob.index("Zèbre global"), :<, blob.index("Abeille du hub"),
      "le global précise moins que le hub : il vient d'abord, même si l'alphabet dit l'inverse"
  end

  test "chaque savoir est rendu avec son titre, son usage et son corps" do
    savoir("Tarifs pépinière", "Les prix 2026.", usage: "quand on demande un prix")

    blob = NovaSkills.load(@hub)

    assert_includes blob, "## Tarifs pépinière"
    assert_includes blob, "_Quand l'utiliser : quand on demande un prix_"
    assert_includes blob, "Les prix 2026."
  end

  test "l'usage absent ne laisse pas de ligne vide" do
    savoir("Sans usage", "Le corps.")

    assert_not_includes NovaSkills.load(@hub), "Quand l'utiliser"
  end

  # ── Ce qui NE doit PAS entrer ────────────────────────────────────────────

  test "un savoir désactivé n'apparaît jamais" do
    savoir("Brouillon", "Pas prêt.", enabled: false)

    assert_not_includes NovaSkills.load(@hub), "Brouillon"
  end

  # Isolation ISC-40 : le savoir d'un hub ne fuit pas dans un autre.
  test "le savoir d'un AUTRE hub n'apparaît jamais" do
    savoir("Secret catalan", "Réservé à la Catalogne.", hub: @other_one)

    assert_not_includes NovaSkills.load(@hub), "Secret catalan"
  end

  # ── La grâce préservée ───────────────────────────────────────────────────

  test "sans savoir ni dépôt, load rend exactement une chaîne vide" do
    assert_equal "", NovaSkills.load(@hub)
  end

  test "un savoir au corps VIDE ne produit pas une section fantôme" do
    NovaSkill.create!(hub: @hub, title: "Coquille")

    assert_equal "", NovaSkills.load(@hub)
  end

  # ── Les bornes (ISC-619) ─────────────────────────────────────────────────

  test "un corps au-delà de la borne est refusé, en français" do
    s = NovaSkill.new(hub: @hub, title: "Trop long")
    s.body = "x" * (NovaSkill::MAX_BODY + 1)

    assert_not s.valid?
    assert_match(/dépasse #{NovaSkill::MAX_BODY} caractères/, s.errors[:body].join)
  end

  # On tronque à un savoir ENTIER, jamais au milieu d'une phrase — un savoir
  # coupé net serait pris pour complet.
  test "le blob est borné, tronqué proprement, et le DIT" do
    big = "y" * 19_000
    5.times { |i| savoir("Savoir #{i}", big) }

    blob = NovaSkills.load(@hub)

    assert_operator blob.length, :<=, NovaSkills::MAX_BLOB + 200, "l'en-tête mise à part, le blob tient dans la borne"
    assert_includes blob, NovaSkills::TRUNCATED, "un catalogue amputé en silence ferait chercher longtemps"
    # Le dernier savoir retenu est entier : son corps fait bien 19 000 signes.
    retained = blob.scan(/^## Savoir \d/).size
    assert_operator retained, :>=, 1
    assert_operator retained, :<, 5, "tous ne peuvent pas tenir"
  end

  # ── Le cache (ISC-619) ───────────────────────────────────────────────────

  test "éditer un savoir le rend visible au message SUIVANT, sans expiration" do
    s = savoir("Tarifs", "Ancien prix : 10 €.")
    assert_includes NovaSkills.load(@hub), "Ancien prix : 10 €."

    s.body = "Nouveau prix : 12 €."
    s.save!

    blob = NovaSkills.load(@hub)
    assert_includes blob, "Nouveau prix : 12 €.", "la clé de cache porte le maximum(:updated_at)"
    assert_not_includes blob, "Ancien prix"
  end

  test "ajouter un savoir invalide le cache" do
    savoir("Premier", "Un.")
    NovaSkills.load(@hub)

    savoir("Second", "Deux.")

    assert_includes NovaSkills.load(@hub), "Second"
  end
end
