require "application_system_test_case"

# Vague « mouvement des retours » — flash qui monte, secousse d'erreur, coche
# qui se trace (skill transitions-dev, cf. docs/design-motion.md). Ces tests
# ne prouvent PAS le rendu pixel (agent-browser est interdit ici — quatre
# autres agents tournent en parallèle) : ils prouvent le MÉCANISME —
# notamment le piège du reflow sur la secousse, qui ne se voit à l'oeil que
# si on regarde deux fois de suite.
class MotionFeedbackTest < ApplicationSystemTestCase
  setup { @user = users(:one) }

  # ---- 12 — Error state shake -----------------------------------------

  test "un identifiant refusé secoue le formulaire de connexion" do
    visit new_session_path(with: "password")
    fill_in "email_address", with: @user.email_address
    fill_in "password", with: "mot-de-passe-faux"
    click_button I18n.t("ui.sign_in")

    assert_selector "#alert"
    assert_selector "form[data-controller~='login-shake'].t-input"
  end

  # Le piège nommé par la doctrine : « sans le reflow, la deuxième erreur ne
  # secoue plus ». `classList.add` sur une classe DÉJÀ présente est un no-op
  # silencieux — sans un retrait suivi d'un reflow AVANT de la reposer,
  # rejouer l'animation échoue. Le banc système force `prefers-reduced-
  # motion: reduce` pour TOUT le projet (`--force-prefers-reduced-motion`,
  # cf. test/application_system_test_case.rb) : l'animation elle-même n'y
  # joue donc jamais (c'est voulu — la garde CSS a été vérifiée en la
  # laissant faire son travail dans le test précédent). Ce qu'on peut et
  # doit prouver ICI, indépendamment de ce réglage, c'est le MÉCANISME : `
  # shake()` retire puis repose `.is-shaking` à CHAQUE appel — jamais un
  # simple `add()` qui échouerait silencieusement au deuxième passage.
  test "la secousse retire puis repose sa classe à chaque appel (piège du reflow)" do
    visit new_session_path(with: "password")

    calls = evaluate_script(<<~JS)
      (() => {
        const form = document.querySelector('[data-controller~="login-shake"]')
        const controller = window.Stimulus.getControllerForElementAndIdentifier(form, "login-shake")
        const cl = form.classList
        const log = []
        cl.add    = (...names) => { log.push([ "add", ...names ]); return DOMTokenList.prototype.add.apply(cl, names) }
        cl.remove = (...names) => { log.push([ "remove", ...names ]); return DOMTokenList.prototype.remove.apply(cl, names) }

        controller.shake()
        controller.shake()
        return log
      })()
    JS

    assert_equal [
      [ "remove", "is-shaking" ], [ "add", "is-shaking" ],
      [ "remove", "is-shaking" ], [ "add", "is-shaking" ]
    ], calls, "chaque secousse doit retirer PUIS reposer la classe — jamais juste l'ajouter"
  end

  # ---- 22 — Toast (flash qui monte) ------------------------------------

  test "le flash de création de projet monte après le montage" do
    sign_in_as @user
    visit new_project_path(return_to: "conceptio") # sans return_to, la page est celle de l'app React
    fill_in "Nom", with: "Cercle Toast"
    click_button I18n.t("ui.creer_le_projet")

    toast = find("[data-controller~='toast']", match: :first)
    assert_includes toast["class"], "t-toast"
    # Deux frames après le montage (double rAF du contrôleur), la classe qui
    # déclenche la transition doit être posée — un état déjà « ouvert » au
    # premier paint ne prouverait rien (aucune transition n'aurait joué).
    assert_selector "[data-controller~='toast'].is-open", wait: 1
  end

  # ---- 25 — Checkbox check (case ronde d'une sous-tâche) ----------------

  test "cocher une sous-tâche pose la longueur réelle du tracé (jamais codée en dur)" do
    hub = @user.memberships.order(:created_at, :id).first.hub
    project = Project.create!(hub: hub, name: "Cercle IT", kind: "academy", creator: @user) # session Academy : la page v1 d'une carte ou d'une colonne n'y est pas redirigée vers React (#292)
    project.project_memberships.create!(user: @user)
    table = project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    triage = table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).first
    card = Recording.compose!(bucket: project, creator: @user, parent: triage, recordable: Card.new, title: "Carte")
    Recording.compose!(bucket: project, creator: @user, parent: card, recordable: Todo.new, title: "Étape 1")

    sign_in_as @user
    visit card_path(card)

    check = find("[data-testid=subtask-check]")
    check.ancestor("button").click
    assert_text "1/1"

    info = evaluate_script(<<~JS)
      (() => {
        const btn = document.querySelector('[data-testid=subtask-check]').closest('button')
        const path = btn.querySelector('svg path')
        return {
          checked: btn.getAttribute('aria-checked'),
          len: parseFloat(path.style.getPropertyValue('--check-len')),
          offset: getComputedStyle(path).strokeDashoffset
        }
      })()
    JS

    assert_equal "true", info["checked"]
    # Le tracé `m5 12 5 5L20 6` mesure ~21,9 unités de viewBox — la marge
    # sert seulement à ne pas figer un chiffre : c'est getTotalLength() qui
    # doit avoir tourné, pas une constante.
    assert info["len"].between?(20, 25), "la longueur doit venir de path.getTotalLength(), pas d'une constante"
    # Banc système = `prefers-reduced-motion: reduce` forcé (garde du
    # projet) : la coche doit donc être DESSINÉE d'emblée, jamais un carré
    # vide en train d'attendre une transition qui ne jouera pas.
    assert_equal "0px", info["offset"]
  end
end
