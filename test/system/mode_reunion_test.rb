require "application_system_test_case"

# ISC-1254→1263 (#1255) — LE MODE RÉUNION AU NAVIGATEUR.
#
# Le parcours que Michael fera : une fiche en mode réunion (ordre du jour,
# « Démarrer »), on décoche la case du composer, la fiche est nettoyée — puis on
# réactive depuis le menu ··· et l'ordre du jour est retrouvé, intact.
#
# **Ce que ce banc NE prouve PAS, et pourquoi** : le passage par la boîte
# `window.confirm` de la désactivation depuis le menu ···. Un clic scripté ne
# l'ouvre pas de façon fiable en headless (Selenium rejette toute boîte non
# gérée, et `accept_confirm` ne la trouve pas) — c'est la même limite que
# `admin_deletes_chat_line_test` documente. Ce qui EST prouvé ici : la
# confirmation est bien POSÉE sur le bon geste, avec le bon texte, et pas sur
# l'autre. Le geste lui-même est éprouvé à la porte du serveur
# (`mode_reunion_web_test`, `api_mode_reunion_test`) et au modèle.
#
# Sert aussi de banc de captures pour la PR.
class ModeReunionTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @user, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.hours.from_now,
                                                                  ends_at: 6.hours.from_now),
                                    title: "Journée pépinière")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @user.id ])
    Current.user = @user
    @entry.agenda_items.create!(kind: "point", title: "Répartition des semis", position: 0, duration_minutes: 20)
    Current.user = nil
    sign_in_as @user
  end

  def ouvrir_le_menu!
    wait_for_stimulus("overflow-menu")
    js_click "[data-testid=overflow-trigger]"
    assert_selector "[data-testid=overflow-panel]", wait: ATTENTE_SERVEUR
  end

  test "la fiche passe de réunion à journée de travail, et revient avec son ordre du jour intact" do
    visit schedule_entry_path(@recording)

    # EN MODE RÉUNION — l'attirail complet.
    assert_selector "[data-testid=agenda-section]", text: "Répartition des semis"
    assert_selector "[data-testid=meeting-start]"
    screenshot_fullpage("mode-reunion-active")

    # LE MENU ··· propose la désactivation, ET elle porte sa confirmation (il y
    # a un ordre du jour à masquer). Le texte dit ce qui se passe VRAIMENT.
    ouvrir_le_menu!
    bouton = find("[data-testid=overflow-panel] [data-testid=meeting-mode-off]")
    assert_equal "Désactiver le mode réunion", bouton.text.strip
    formulaire = find("[data-testid=overflow-panel] [data-testid=meeting-mode-form]", visible: :all)
    confirmation = formulaire["data-turbo-confirm"].to_s
    assert_includes confirmation, "masqués"
    assert_includes confirmation, "Rien n'est supprimé"
    screenshot_fullpage("mode-reunion-menu")

    # DÉCOCHER LA CASE DU COMPOSER — le second chemin, celui qui n'a pas de
    # boîte de confirmation à franchir (ISC-1254 : même porte de modèle).
    visit edit_schedule_entry_path(@recording)
    assert_selector "[data-testid=meeting-mode-row]", text: "Cet événement est une réunion"
    screenshot_fullpage("mode-reunion-composer")
    assert find("[data-testid=meeting-mode-toggle]", visible: :all).checked?,
           "la case reflète l'état : l'événement est en mode réunion"
    # #1350 — c'est `js_click` : même `find`, même `.click()` scripté, et le socle
    # refait la capture au moment du geste.
    js_click "[data-testid=meeting-mode-toggle]", visible: :all
    assert_not find("[data-testid=meeting-mode-toggle]", visible: :all).checked?
    js_submit "[data-testid=event-submit]"
    assert_eventually(false) { @entry.reload.meeting_mode? }

    # HORS MODE — la fiche est nettoyée. Pas masquée : plus rendue du tout.
    visit schedule_entry_path(@recording)
    assert_no_selector "[data-testid=agenda-section]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=meeting-start]"
    assert_equal 1, @entry.agenda_items.count, "rien n'est supprimé — c'est un masquage"
    screenshot_fullpage("mode-reunion-desactive")

    # RÉACTIVER DEPUIS LE MENU — aucune confirmation (le geste n'enlève rien),
    # et l'ordre du jour revient intact.
    ouvrir_le_menu!
    formulaire = find("[data-testid=overflow-panel] [data-testid=meeting-mode-form]", visible: :all)
    assert_nil formulaire["data-turbo-confirm"], "activer ne se confirme jamais"
    js_click "[data-testid=overflow-panel] [data-testid=meeting-mode-on]"

    assert_selector "[data-testid=agenda-section]", text: "Répartition des semis", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=meeting-start]"
    assert_eventually(true) { @entry.reload.meeting_mode? }
  end
end
