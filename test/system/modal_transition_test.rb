require "application_system_test_case"

# 06-modal (docs/design-motion.md) : la modale grandit à l'ouverture, se referme
# plus doucement. Ce que ce banc prouve — au-delà des tests déjà verts qui ne
# regardaient QUE l'attribut [open] : la classe .is-open s'ajoute vraiment après
# l'ouverture (le double requestAnimationFrame de modal_controller.js ne bloque
# pas la boîte fermée pour de bon), ET surtout que la modale FINIT par se
# fermer — pas de .is-closing qui reste collée, pas de [open] qui survit au
# minuteur. Banc : la modale « En faire une activité » du carnet d'Academy
# (le lanceur de retour, banc d'origine, n'ouvre plus de modale depuis le
# 2026-10-17 : il mène à un message direct).
class ModalTransitionTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "academio", hub: @hub)
    @hub.idea_notes.create!(title: "Atelier vannerie")
  end

  def ouvrir_le_banc
    sign_in_as @user
    visit academio_ideas_path(nouveau: 1)
    assert_selector "[data-testid=idea-promote]", wait: ATTENTE_SERVEUR
    js_click "[data-testid=idea-promote]"
  end

  test "l'ouverture ajoute is-open, la fermeture retire is-open/is-closing et [open]" do
    ouvrir_le_banc
    assert_selector "[data-testid=idea-promote-modal][open]", wait: ATTENTE_SERVEUR
    dialog = find("[data-testid=idea-promote-modal]", visible: false)
    assert dialog[:class].split.include?("is-open"),
      "la boîte ouverte porte .is-open (classe : #{dialog[:class]})"

    js_click "[data-testid=idea-promote-cancel]"

    # La fermeture est ASYNCHRONE (le vrai close() natif est retardé du temps
    # de la transition) : assert_no_selector attend, c'est le point du test —
    # une assertion qui passerait instantanément ne prouverait rien de plus
    # que le test existant sur [add-tool-modal].
    assert_no_selector "[data-testid=idea-promote-modal][open]", wait: ATTENTE_SERVEUR

    # La preuve qui manquait : rien ne reste accroché après la fermeture. Une
    # modale qui ne se ferme JAMAIS vraiment (.is-closing collée, [open] qui
    # persiste en DOM caché) serait pire que pas d'animation du tout.
    # #1042 — CAUSE NOMMÉE : lecture INSTANTANÉE d'un effet asynchrone (la même
    # que #999 sur le lanceur de retour). `[open]` peut disparaître par la voie
    # native pendant que `.is-closing` attend encore le minuteur de transition :
    # les deux effets d'une même fermeture n'arrivent pas ensemble. Une
    # assertion qui ré-interroge le DOM prouve la même chose — « rien ne reste
    # accroché » — sans parier sur l'instant où on regarde.
    assert_no_selector "[data-testid=idea-promote-modal].is-closing", visible: :all, wait: ATTENTE_SERVEUR
    dialog_after = find("[data-testid=idea-promote-modal]", visible: false)
    # Selenium/Capybara rend un attribut booléen absent par la chaîne "false"
    # (pas nil) — cf. la valeur affichée par le run précédent de ce test.
    refute_equal "true", dialog_after[:open].to_s,
      "le <dialog> ne doit plus porter [open] après la fermeture"

    # Et l'on peut rouvrir tout de suite — la fermeture n'a rien laissé bloqué.
    js_click "[data-testid=idea-promote]"
    assert_selector "[data-testid=idea-promote-modal][open]", wait: ATTENTE_SERVEUR
  end

  test "Échap ferme aussi en passant par la transition, pas en direct" do
    ouvrir_le_banc
    assert_selector "[data-testid=idea-promote-modal][open]", wait: ATTENTE_SERVEUR

    find("[data-testid=idea-promote-modal]").send_keys(:escape)
    assert_no_selector "[data-testid=idea-promote-modal][open]", wait: ATTENTE_SERVEUR

    # #1042 — même cause que ci-dessus : on attend l'effet, on ne le surprend pas.
    assert_no_selector "[data-testid=idea-promote-modal].is-closing", visible: :all, wait: ATTENTE_SERVEUR
  end
end
