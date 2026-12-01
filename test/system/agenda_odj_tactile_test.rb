require "application_system_test_case"

# ISC-1589→1592 — RÉORDONNER L'ORDRE DU JOUR AU DOIGT (retour Julie, iPad,
# 2026-09-29 : « ça n'allait pas » ; au Mac, Michael y arrivait sans peine).
#
# Le drag de l'ODJ reposait sur le glisser-déposer HTML5 (`draggable`,
# `dragstart`/`drop`) : c'est l'API de la SOURIS. Au doigt, Safari iPadOS ne la
# déclenche qu'après un appui long, en concurrence avec la sélection de texte,
# l'aperçu des liens et le défilement de la page — et une poignée de 14 px
# n'est pas une cible pour un doigt. Le patron de `agenda_odj_test` (DragEvent
# synthétisés) ne pouvait pas le voir : il PRÉSUPPOSE que le navigateur a
# démarré un drag HTML5.
#
# Ce banc-ci passe par le VRAI chemin d'entrée tactile : des `touchStart /
# touchMove / touchEnd` injectés au niveau du navigateur par le protocole
# DevTools (Input.dispatchTouchEvent). Chrome en dérive lui-même les
# PointerEvent `pointerType: "touch"` — exactement ce qu'un doigt produit.
class AgendaOdjTactileTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    @project.project_memberships.create!(user: @orga)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    Current.user = @orga
    @meteo = @entry.agenda_items.create!(kind: "point", title: "Météo", duration_minutes: 15, position: 0)
    @bilan = @entry.agenda_items.create!(kind: "point", title: "Bilan du cursus", duration_minutes: 30, position: 1)
    @suite = @entry.agenda_items.create!(kind: "point", title: "Suite de l'automne", duration_minutes: 20, position: 2)
    Current.user = nil
  end

  def centre(selector)
    page.evaluate_script(<<~JS, find(selector))
      (() => { const r = arguments[0].getBoundingClientRect();
               return [r.left + r.width / 2, r.top + r.height / 2] })()
    JS
  end

  def toucher(type, x, y)
    points = type == "touchEnd" ? [] : [ { x: x.round, y: y.round, id: 1, radiusX: 8, radiusY: 8, force: 1 } ]
    page.driver.browser.execute_cdp("Input.dispatchTouchEvent", type: type, touchPoints: points)
  end

  # Le doigt pose la poignée de `from`, glisse par petits pas jusqu'au HAUT de
  # la ligne `to`, et se lève — comme une main, pas comme un saut.
  def glisser_au_doigt(from_row, to_row)
    # Les coordonnées du geste sont celles de la FENÊTRE : depuis que le
    # formulaire d'ajout est passé en tête de l'ordre du jour (#1849), les
    # lignes tombent sous la ligne de flottaison. On amène la zone au centre.
    page.execute_script("arguments[0].scrollIntoView({ block: 'center' })", find(from_row))
    x0, y0 = centre("#{from_row} [data-testid=agenda-drag-handle]")
    cible = page.evaluate_script("(() => { const r = arguments[0].getBoundingClientRect(); return r.top + 4 })()", find(to_row))
    doigt = Selenium::WebDriver::Interactions.pointer(:touch, name: "doigt")
    geste = page.driver.browser.action(devices: [ doigt ])
    geste.move_to_location(x0.round, y0.round).pointer_down(:left)
    8.times { |i| geste.move_to_location(x0.round, (y0 + (cible - y0) * (i + 1) / 8.0).round, duration: 0.05) }
    geste.release.perform
  end

  test "au doigt, l'organisateur remonte un point en tête : l'ordre est persisté et rediffusé" do
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true, maxTouchPoints: 5)
    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-point]", count: 3, wait: ATTENTE_SERVEUR

    glisser_au_doigt "#row_agenda_item_#{@suite.id}", "#row_agenda_item_#{@meteo.id}"

    assert_eventually(true) { @entry.agenda_items.reload.first == @suite }
    assert_equal [ @suite, @meteo, @bilan ], @entry.agenda_items.reload.to_a
    assert_equal [ "Suite de l'automne", "Météo", "Bilan du cursus" ],
                 all("[data-testid=agenda-item-title]").map(&:text)
    screenshot_responsive("odj-au-doigt")
  end

  test "la poignée est une cible pour un doigt : au moins 44 × 44 px" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-point]", count: 3, wait: ATTENTE_SERVEUR
    w, h = page.evaluate_script(<<~JS, find("#row_agenda_item_#{@meteo.id} [data-testid=agenda-drag-handle]"))
      (() => { const r = arguments[0].getBoundingClientRect(); return [r.width, r.height] })()
    JS
    assert_operator w, :>=, 44, "largeur de la poignée : #{w}px"
    assert_operator h, :>=, 44, "hauteur de la poignée : #{h}px"
  end
end
