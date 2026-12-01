require "application_system_test_case"

# La barre permanente à 390 px (retour du 2026-09-29, capture de la fiche
# d'une réunion) : les actions de droite — signet, « Démarrer la réunion »,
# « Modifier », ··· — prennent toute la largeur, la zone de gauche tombe à
# zéro, et la pastille d'accès « Sur invitation », qui ne rétrécit pas, en
# DÉBORDAIT pour se peindre sous « Démarrer la réunion ». Deux libellés l'un
# sur l'autre, illisibles tous les deux.
class PermaToolbarMobileTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga, access: "invite_only")
    @project.project_memberships.create!(user: @orga)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @recording.recordable.designate_organizers!([ @orga.id ])
  end

  test "à 390 px, rien de la zone de gauche ne passe sous les actions de droite" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=meeting-start]", wait: ATTENTE_SERVEUR
    emuler_viewport!(390, 844, dpr: 1, mobile: true)

    chevauchements = page.evaluate_script(<<~JS)
      (() => {
        const barre = document.querySelector("[data-testid=perma-toolbar]")
        const actions = barre.querySelector(":scope > div > div.flex-none").getBoundingClientRect()
        // Tout ce qui se PEINT à gauche : fil d'Ariane et pastille d'accès,
        // mesurés dans ce qui reste visible de leur zone (un débordement rogné
        // ne se voit pas, il ne compte pas).
        const gauche = barre.querySelector(":scope > div > div.min-w-0")
        return [...gauche.querySelectorAll("a, span")].map((el) => {
          const r = el.getBoundingClientRect()
          let droite = r.right
          for (let a = el.parentElement; a && gauche.contains(a); a = a.parentElement) {
            if (getComputedStyle(a).overflowX !== "visible") droite = Math.min(droite, a.getBoundingClientRect().right)
          }
          return { texte: el.textContent.trim(), droite, width: r.width }
        }).filter((e) => e.width > 0 && e.droite > actions.left + 0.5)
      })()
    JS
    assert_empty chevauchements, "passe sous les actions : #{chevauchements.inspect}"
    screenshot_responsive("barre-permanente-reunion")
  end
end
