require "application_system_test_case"

# Michael, 2026-09-30 — « quand je modifie un événement, j'ai besoin de pouvoir
# modifier le projet lié dans le formulaire (dropdown dynamique) ». Le contrat
# serveur est tenu par `schedule_entry_move_web_test` ; ce banc prouve le GESTE
# au navigateur : le champ projet partagé prend la main (recherche au clavier,
# insensible aux accents), le choix atterrit dans le `<select>` soumis, et
# « Enregistrer » pose l'événement dans le calendrier de l'autre projet.
class ScheduleEntryMoveTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @source = Project.create!(hub: @hub, name: "Cercle interne", kind: "circle", creator: @user, access: "all_access")
    @cible = Project.create!(hub: @hub, name: "Pépinière-école", kind: "circle", creator: @user, access: "all_access")
    [ @source, @cible ].each do |p|
      p.project_memberships.create!(user: @user)
      p.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)
    end
    schedule = @source.tools.find_by!(kind: "schedule").root_recording
    @recording = Recording.compose!(bucket: @source, creator: @user, parent: schedule,
                                    recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 14)),
                                    title: "Atelier greffe")
  end

  test "chercher « pepin », choisir, enregistrer : l'événement change de projet" do
    sign_in_as @user
    visit edit_schedule_entry_path(@recording, ancienne: 1)
    assert_selector "[data-testid=event-project-button]", text: "Cercle interne", wait: ATTENTE_SERVEUR

    js_click "[data-testid=event-project-button]"
    assert_selector "[data-testid=event-project-search]"
    js_fill "prf-event-project-search", "pepin"
    within "[data-testid=event-project-list]" do
      assert_text "Pépinière-école"
      assert_no_text "Cercle interne"
    end
    js_click "[data-testid=event-project-list] [data-value]:not([hidden])"
    assert_selector "[data-testid=event-project-button]", text: "Pépinière-école"
    assert_equal @cible.id.to_s, find("[data-testid=event-project-select]", visible: :all).value

    js_submit "[data-testid=event-submit]"
    # L'enregistrement finit sur l'Agenda React ; le message « déplacé dans … » est gardé par
    # `schedule_entry_move_web_test` (flash), le déménagement se lit en base.
    assert_current_path(%r{\A/app/agenda}, wait: ATTENTE_SERVEUR)
    assert_equal @cible.id, @recording.reload.bucket_id
  end
end
