require "test_helper"

# #1295 → #1299 — les conditions générales d'inscription à une activité Academy
# sont un texte CONTRACTUEL rendu depuis `config/locales/fr.yml` →
# `public.legal.terms.sections`, dans la modale du formulaire public
# (`app/views/public/inscriptions/_legal_dialog.html.erb`).
#
# Cinq clauses ont été reformulées à la demande d'un membre. Une reformulation
# de texte ne casse aucun test : elle peut donc être à moitié appliquée, ou
# réintroduite par un merge, sans qu'un seul feu passe au rouge. D'où cette
# garde, dans la même famille que `I18nLocalesDoublonsTest` — un scan qui rend
# probeable une règle que la relecture humaine rate sur un fichier de 4000
# lignes.
#
# Elle tient DEUX choses : la clause neuve est là, et l'ancienne n'a survécu
# nulle part dans `config/locales/` (sinon la contradiction se déplace au lieu
# de disparaître).
class ConditionsGeneralesActivitesTest < ActiveSupport::TestCase
  # Chaque entrée : [n° d'issue, article, phrase RETIRÉE, phrase ATTENDUE].
  CLAUSES = [
    [ 1299, "3. Paiement",
      "Le non-versement du solde vaut annulation.",
      "L'ASBL Semisto se réserve le droit d'annuler l'inscription en cas de non-paiement de l'intégralité du solde dans les délais impartis." ],
    [ 1298, "4. Annulation par le·la participant·e",
      "Moins de 14 jours : aucun remboursement, sauf si une personne tierce reprend la place avant le démarrage.",
      "Exception : Quel que soit le moment de l'annulation, si la place est reprise par une personne en liste d'attente ou par un remplaçant proposé par le participant, la totalité de la somme payée est remboursée." ],
    [ 1297, "8. Changements de programme",
      "Les changements de dernière minute sont communiqués rapidement, notamment par téléphone.",
      "En cas de modification de dernière minute, les participants seront informés dans les plus brefs délais par e-mail et/ou SMS." ],
    [ 1296, "10. Vivre ensemble",
      "Semisto peut exclure un·e participant·e en cas de problème sérieux",
      "Seul un représentant de l'ASBL Semisto ou le·la formateur·trice en charge de la session est habilité·e à décider de l'exclusion d'un·e participant·e." ],
    [ 1295, "11. Droit à l'image",
      "Les photos prises par les participant·e·s restent à usage privé, avec l'accord des personnes concernées.",
      "La prise de photos par un·e participant·e nécessite l'accord préalable des personnes concernées. Ces clichés sont strictement réservés à un usage privé et ne peuvent en aucun cas être publiés sur les réseaux sociaux ni sur tout autre support." ]
  ].freeze

  def corps_de_larticle(titre)
    section = I18n.t("public.legal.terms.sections", locale: :fr).find { |s| s[:title] == titre }
    assert section, "article « #{titre} » introuvable dans public.legal.terms.sections"
    section[:body]
  end

  CLAUSES.each do |issue, titre, ancienne, attendue|
    test "##{issue} — l'article « #{titre} » porte la clause reformulée" do
      corps = corps_de_larticle(titre)
      assert_includes corps, attendue,
                      "la clause de ##{issue} manque à l'article « #{titre} » — corps actuel : #{corps}"
      assert_not_includes corps, ancienne,
                          "l'ancienne clause de ##{issue} est encore là dans l'article « #{titre} »"
    end
  end

  test "aucune ancienne clause ne survit ailleurs dans config/locales" do
    contenus = Dir.glob(Rails.root.join("config/locales/**/*.yml")).sort.to_h do |f|
      [ f.delete_prefix("#{Rails.root}/"), File.read(f, encoding: "UTF-8") ]
    end

    survivances = CLAUSES.flat_map do |issue, _titre, ancienne, _attendue|
      contenus.filter_map do |fichier, texte|
        "#{fichier} porte encore l'ancienne clause de ##{issue} : « #{ancienne} »" if texte.include?(ancienne)
      end
    end

    assert_empty survivances, <<~MSG
      #{survivances.size} ancienne(s) clause(s) des conditions générales encore présente(s).
      Un texte contractuel qui vit à deux endroits finit par se contredire :
      #{survivances.join("\n")}
    MSG
  end

  # La version persistée dans `form_data["terms_version"]` EST la preuve de ce que
  # la personne a accepté. Elle doit donc suivre la date affichée en tête de la
  # modale : deux dates qui divergent, c'est une preuve de consentement qui ne
  # désigne plus le bon texte.
  test "la version des CGV persistée correspond à la date affichée dans la modale" do
    version = Public::InscriptionsController::TERMS_VERSION
    attendue = I18n.l(Date.parse(version), format: :long, locale: :fr)

    assert_equal "Dernière mise à jour : #{attendue}",
                 I18n.t("public.legal.terms.updated", locale: :fr),
                 "TERMS_VERSION (#{version}) et `public.legal.terms.updated` ne désignent pas le même jour — " \
                 "bumpe les deux ensemble quand le contenu de public.legal.* change."
  end
end
