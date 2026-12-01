require "application_system_test_case"

# Retour Michael (2026-10-07) : « Academy - Types : rien ne se passe quand je
# clique sur "ajouter un type" (sur mobile) ».
#
# La cause valait pour les QUATRE référentiels Academio (Types, Lieux, Congés,
# Idées) et sur toutes les largeurs : sous une lentille, `shared/_interface_header`
# déplace les actions de page dans la barre permanente (#577), que le layout rend
# HORS du disclosure qui enveloppe la vue. Une action `disclosure#toggle`
# n'est entendue que par un contrôleur ANCÊTRE : le bouton
# n'en avait plus, et le clic tombait dans le vide. Les bancs ne le voyaient pas
# parce qu'ils ouvraient le panneau par script (« le clic se perd en headless »).
#
# Ici, on CLIQUE le vrai bouton, desktop puis mobile, et on attend le champ.
# (Types : depuis le 2026-10-28, le bouton ouvre une PAGE, cf. academio_referentiels_test.)
class AcademioBoutonAjoutTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
  end

  ECRANS = {
    lieux:     [ :academio_locations_path, "new-location", "new-location-name" ],
    idees:     [ :academio_ideas_path,     "new-idea",    "new-idea-title" ]
  }.freeze

  def assert_bouton_ouvre_le_formulaire(chemin, bouton, champ)
    visit public_send(chemin)
    panneau = find(".tn-acc-panel", visible: :all)
    assert panneau.evaluate_script("this.inert"), "le formulaire doit démarrer replié"

    find("[data-testid=#{bouton}]").click

    assert_selector ".tn-acc-panel:not([inert])", visible: :all
    assert_selector "[data-controller~=disclosure][data-disclosure-open-value=true] > .tn-acc-panel", visible: :all
    assert_selector "[data-testid=#{champ}]" if champ

    # Un second clic replie : c'est un bouton bascule.
    find("[data-testid=#{bouton}]").click
    assert_selector ".tn-acc-panel[inert]", visible: :all
  end

  ECRANS.each do |nom, (chemin, bouton, champ)|
    test "#{nom} : le bouton d'en-tête ouvre le formulaire (desktop)" do
      sign_in_as @user
      assert_bouton_ouvre_le_formulaire(chemin, bouton, champ)
    end

    test "#{nom} : le bouton d'en-tête ouvre le formulaire (mobile)" do
      sign_in_as @user
      en_mobile { assert_bouton_ouvre_le_formulaire(chemin, bouton, champ) }
    end
  end
end
