require "test_helper"

# #1176 — LES RÈGLES, SANS BASE (ISC-1099 → ISC-1101).
#
# Un test par règle ET un test par cas d'ABSTENTION. L'abstention est ici le
# critère le plus important : un faux positif renomme une vraie personne, et
# personne ne s'en aperçoit avant l'e-mail de trop.
class ContactNameNormalizerTest < ActiveSupport::TestCase
  # ── ISC-1099 — nettoyage, et RIEN de plus ────────────────────────────────

  test "nettoyer enlève les espaces de tête, de queue et les doublons internes" do
    assert_equal "Jean Pierre", ContactNameNormalizer.clean("  Jean   Pierre  ")
  end

  test "nettoyer normalise les espaces insécables" do
    assert_equal "Jean Dupont", ContactNameNormalizer.clean("Jean Dupont")
    assert_equal "Jean Dupont", ContactNameNormalizer.clean("Jean Dupont")
  end

  test "nettoyer ramène une chaîne vide à nil, jamais à une chaîne vide" do
    assert_nil ContactNameNormalizer.clean("   ")
    assert_nil ContactNameNormalizer.clean("")
    assert_nil ContactNameNormalizer.clean(nil)
  end

  test "nettoyer ne force JAMAIS la casse" do
    [ "van den Berg", "d'Hondt", "McCarthy", "PEETERS", "peeters" ].each do |name|
      assert_equal name, ContactNameNormalizer.clean(name), "#{name} doit sortir intact du nettoyage"
    end
  end

  # ── ISC-1101 — la casse, particules et traits d'union respectés ──────────

  test "casse_civile recase un nom entièrement en capitales" do
    assert_equal "Peeters", ContactNameNormalizer.civil_case("PEETERS")
  end

  test "casse_civile recase un nom entièrement en minuscules" do
    assert_equal "Peeters", ContactNameNormalizer.civil_case("peeters")
  end

  test "casse_civile respecte les traits d'union" do
    assert_equal "Jean-Pierre", ContactNameNormalizer.civil_case("JEAN-PIERRE")
    assert_equal "Jean-Pierre", ContactNameNormalizer.civil_case("jean-pierre")
  end

  test "casse_civile respecte les apostrophes" do
    assert_equal "D'Hondt", ContactNameNormalizer.civil_case("D'HONDT")
    assert_equal "O'Brien", ContactNameNormalizer.civil_case("o'brien")
  end

  test "casse_civile garde les particules en minuscules" do
    assert_equal "van den Berg", ContactNameNormalizer.civil_case("VAN DEN BERG")
    assert_equal "de Villers", ContactNameNormalizer.civil_case("DE VILLERS")
  end

  test "casse_civile ne touche PAS une casse mixte plausible" do
    [ "McCarthy", "van der Meulen", "D'Hondt", "Di Rupo", "Jean-Pierre" ].each do |name|
      assert_equal name, ContactNameNormalizer.civil_case(name), "#{name} est plausible : ne pas y toucher"
    end
  end

  test "casse_civile recase les lettres accentuées" do
    assert_equal "Étienne", ContactNameNormalizer.civil_case("ÉTIENNE")
  end

  # ── ISC-1100, règle 1 — un seul champ en CAPITALES ───────────────────────

  test "règle 1 — le champ en capitales est le nom de famille" do
    v = normalizer.verdict(first_name: "GIRARDIN", last_name: "Arnaud")
    assert v.inversion?, "GIRARDIN / Arnaud doit être redressé"
    assert_equal :capitales, v.rule
    assert_equal "Arnaud", v.first_name
    assert_equal "Girardin", v.name
  end

  test "règle 1 — l'ordre déjà juste n'est pas inversé" do
    v = normalizer.verdict(first_name: "Arnaud", last_name: "GIRARDIN")
    assert_not v.inversion?
    assert_equal :capitales, v.rule
    assert_equal "Arnaud", v.first_name
    assert_equal "Girardin", v.name
  end

  test "règle 1 — les particules ne comptent pas dans les capitales" do
    v = normalizer.verdict(first_name: "VAN DEN BERG", last_name: "Marie-Claire")
    assert v.inversion?
    assert_equal :capitales, v.rule
    assert_equal "Marie-Claire", v.first_name
    assert_equal "van den Berg", v.name
  end

  test "règle 1 — une initiale isolée ne prouve rien (moins de deux lettres)" do
    assert_not ContactNameNormalizer.all_in_capitales?("A.")
    assert ContactNameNormalizer.all_in_capitales?("AB")
  end

  # ── ISC-1100, règle 2 — un seul champ est un prénom connu ────────────────

  test "règle 2 — le champ qui est un prénom connu est le prénom" do
    v = normalizer.verdict(first_name: "Peeters", last_name: "Alain")
    assert v.inversion?
    assert_equal :prenom_connu, v.rule
    assert_equal "Alain", v.first_name
    assert_equal "Peeters", v.name
  end

  test "règle 2 — un ordre déjà juste conclut sans inverser" do
    v = normalizer.verdict(first_name: "Christian", last_name: "Aubry")
    assert_not v.inversion?
    assert_equal :prenom_connu, v.rule
  end

  test "règle 2 — les prénoms du CRM enrichissent le socle embarqué" do
    n = ContactNameNormalizer.new(known_first_names: [ "Maëlle" ])
    v = n.verdict(first_name: "Peeters", last_name: "Maëlle")
    assert v.inversion?
    assert_equal :prenom_connu, v.rule
    assert_equal "Maëlle", v.first_name
  end

  # ── ISC-1100, règle 3 — les abstentions, un test chacune ─────────────────

  test "abstention — les DEUX champs en capitales, et aucun prénom connu" do
    v = normalizer.verdict(first_name: "PEETERS", last_name: "LEROUX")
    assert_not v.inversion?, "aucune règle ne conclut : ne rien inverser"
    assert v.ambiguous?
    assert_equal :aucune, v.rule
    # La casse, elle, se répare quand même — les deux gestes sont indépendants.
    assert_equal "Peeters", v.first_name
    assert_equal "Leroux", v.name
  end

  test "abstention — les DEUX champs en minuscules, et aucun prénom connu" do
    v = normalizer.verdict(first_name: "peeters", last_name: "leroux")
    assert_not v.inversion?
    assert v.ambiguous?
  end

  test "abstention — un champ vide : la fiche est incomplète, pas ambiguë" do
    v = normalizer.verdict(first_name: "GIRARDIN", last_name: nil)
    assert_not v.inversion?
    assert_not v.ambiguous?, "une fiche à moitié vide ne se répare pas par heuristique"
    assert_equal :champ_manquant, v.rule
    assert_equal "Girardin", v.first_name, "la casse se répare quand même : les deux gestes sont indépendants"
    assert_nil v.name
  end

  test "abstention — un nom composé et une particule restent à leur place" do
    v = normalizer.verdict(first_name: "Marie-Claire", last_name: "Van den Berg")
    assert_not v.inversion?
    assert_equal "Marie-Claire", v.first_name
    assert_equal "Van den Berg", v.name, "casse mixte plausible : intacte"
  end

  test "abstention — un contact organisation n'est jamais redressé ni recasé" do
    v = normalizer.verdict(first_name: "SEMISTO", last_name: "asbl", kind: "organisation")
    assert_not v.inversion?
    assert_equal :organisation, v.rule
    assert_equal "SEMISTO", v.first_name
    assert_equal "asbl", v.name
  end

  test "abstention — un mot qui est prénom ET nom des deux côtés du CRM" do
    n = ContactNameNormalizer.new(ambiguous_words: %w[martin simon laurent])
    %w[Martin Simon Laurent].each do |word|
      v = n.verdict(first_name: "Dupont", last_name: word)
      assert_not v.inversion?, "#{word} figure des deux côtés : la règle 2 doit s'abstenir"
      assert v.ambiguous?
    end
  end

  test "abstention — deux prénoms connus face à face ne concluent pas" do
    v = normalizer.verdict(first_name: "Simon", last_name: "Laurent")
    assert_not v.inversion?
    assert v.ambiguous?
  end

  # ── Idempotence de la règle elle-même ────────────────────────────────────

  test "le verdict est stable : rejoué sur son propre résultat, il ne bouge plus" do
    v1 = normalizer.verdict(first_name: "GIRARDIN", last_name: "Arnaud")
    v2 = normalizer.verdict(first_name: v1.first_name, last_name: v1.name)
    assert_equal [ v1.first_name, v1.name ], [ v2.first_name, v2.name ]
    assert_not v2.inversion?
  end

  private

  def normalizer = @normalizer ||= ContactNameNormalizer.new
end
