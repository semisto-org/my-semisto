require "application_system_test_case"

# #1030 — l'écran « Toute l'activité », relu. Ce que seul un navigateur peut
# dire : que la pastille de date est bien CALÉE À GAUCHE des activités du jour
# sur écran large et AU-DESSUS en étroit, que la pastille de projet prend
# vraiment la couleur de son pôle, et qu'aucun débordement horizontal n'apparaît
# à 390 px.
#
# Ce test succède à celui de #773, qui mesurait l'étiquette de date en texte et
# la frise — deux objets que cette passe retire.
class ActivityDesignSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @user.update!(full_name: "Michael Brasseur")
    @other_one.update!(full_name: "Anne Dupont")
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }
    @hub.ensure_default_poles!

    @project = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle", creator: @user,
                              pole: @hub.poles.find_by(canonical_key: "in_situ"))
    @project.project_memberships.find_or_create_by!(user: @user) { |m| m.starred = true }
    @project.project_memberships.find_or_create_by!(user: @other_one)
    @cursus = Project.create!(hub: @hub, name: "Cursus 2026-2027", kind: "circle", creator: @user,
                              pole: @hub.poles.find_by(canonical_key: "academy"))
    @cursus.project_memberships.find_or_create_by!(user: @user)
    @without_pole = Project.create!(hub: @hub, name: "Ateliers du samedi", kind: "circle", creator: @user)
    @without_pole.project_memberships.find_or_create_by!(user: @user)

    # Deux journées séparées par un trou : la pastille, le silence et le nombre de
    # personnes actives se lisent alors tous les trois. Même fabrique que
    # `activity_silences_test` : on passe par la spine (`record_event!`) puis on
    # antidate — un `Event.create!` à la main inventerait des colonnes que le
    # modèle n'a pas.
    scene = [
      [ @project, Message.new, "Point météo de la semaine", @user, Time.current.middle_of_day ],
      [ @project, Todo.new, "Commander les tuteurs", @other_one, Time.current.middle_of_day - 1.hour ],
      [ @cursus, Document.new, "Guide de plantation", @user, Time.current.middle_of_day - 2.hours ],
      [ @without_pole, Message.new, "Programme d'automne", @user, Time.current.middle_of_day - 3.hours ],
      [ @project, Message.new, "Stock de godets", @user, 9.days.ago.middle_of_day ]
    ]
    scene.each do |project, recordable, title, actor, at_time|
      board = (@boards ||= {})[project.id] ||=
        project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
      r = Recording.compose!(bucket: project, creator: actor, parent: board, recordable: recordable, title: title)
      r.record_event!(actor: actor, action: "created")
      Event.where(target: r).update_all(created_at: at_time)
    end
  end

  # La géométrie de la journée : où est la pastille par rapport au bloc d'activités.
  GEOMETRY = <<~JS.freeze
    (() => {
      const jour = document.querySelector('[data-testid=activity-day]')
      const chip = jour.querySelector('[data-testid=date-chip]')
      const corps = jour.querySelector('[data-testid=activity-wrapup]')
      const c = chip.getBoundingClientRect(), b = corps.getBoundingClientRect()
      return { chipDroite: Math.round(c.right), corpsGauche: Math.round(b.left),
               chipBas: Math.round(c.bottom), corpsHaut: Math.round(b.top),
               title: chip.getAttribute('title') }
    })()
  JS

  test "la pastille de date est à gauche en large, au-dessus en étroit" do
    sign_in_as @user
    visit activity_feed_path
    assert_selector "[data-testid=activity-day]", wait: SERVER_WAIT
    assert_selector "[data-testid=date-chip]"

    wide = page.evaluate_script(GEOMETRY)
    assert_operator wide["chipDroite"], :<=, wide["corpsGauche"],
      "sur écran large, les activités du jour se lisent À DROITE de la pastille"
    # L'infobulle porte la date COMPLÈTE : la pastille abrège par construction.
    assert_equal I18n.l(Date.current, format: :long_with_weekday), wide["title"]

    screenshot_responsive("1030-apres-activite")

    on_mobile do |viewport|
      assert_equal 390, viewport, "le viewport doit vraiment faire 390 px, sinon la mesure ment"
      narrow = page.evaluate_script(GEOMETRY)
      assert_operator narrow["chipBas"], :<=, narrow["corpsHaut"],
        "en étroit, la pastille reprend sa place AU-DESSUS du bloc"
      assert_operator narrow["corpsGauche"], :<, 40,
        "…et le bloc reprend toute la largeur, il ne reste pas en colonne de droite"
      puts "SHOT mobile: #{page.save_screenshot(Rails.root.join('tmp/screenshots/1030-apres-activite-390.png').to_s)}"
    end
  end

  test "aucun débordement horizontal, desktop et téléphone" do
    sign_in_as @user
    visit activity_feed_path
    assert_selector "[data-testid=activity-day]", wait: SERVER_WAIT

    overflow = page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
    assert overflow <= 0, "débordement de #{overflow} px au bureau"

    on_mobile do |viewport|
      assert_equal 390, viewport
      deb = page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
      assert deb <= 0, "débordement de #{deb} px à 390"
      # L'oracle : la page ne s'est pas décalée d'un pixel vers la droite.
      assert_equal 0, page.evaluate_script("window.scrollX")
    end
  end

  test "la pastille de projet prend la couleur de son pôle, et reste neutre sans pôle" do
    sign_in_as @user
    visit activity_feed_path
    assert_selector "[data-testid=wrapup-project-pill]", wait: SERVER_WAIT

    measures = page.evaluate_script(<<~JS)
      (() => {
        const lu = (sel) => {
          const p = document.querySelector(sel)
          if (!p) return null
          const s = getComputedStyle(p)
          return { background: s.backgroundColor, text: s.color, radius: s.borderTopLeftRadius }
        }
        return { pole: lu('[data-testid=wrapup-project-pill][data-pole=in_situ]'),
                 neutral: lu('[data-testid=wrapup-project-pill][data-pole=none]') }
      })()
    JS

    assert measures["pole"], "le projet du pôle In Situ doit avoir sa pastille"
    assert measures["neutral"], "le projet sans pôle doit avoir la sienne"
    assert_not_equal measures["pole"]["background"], measures["neutral"]["background"],
      "la pastille d'un projet à pôle ne se confond pas avec la neutre"
    assert_not_equal "rgb(255, 255, 255)", measures["pole"]["text"],
      "sur un fond doux, l'encre est sombre — pas le blanc de la pastille neutre"
    assert_equal "32px", measures["pole"]["radius"], "c'est la MÊME pastille, pas une seconde forme"

    # L'étoile est celle de la personne qui regarde : ce projet est étoilé par
    # elle, et il ouvre le résumé. On mesure DANS UNE JOURNÉE — le fil en compte
    # deux, et « Verger de Yvoir » a bougé les deux jours : compter les étoiles de
    # toute la page reviendrait à compter les journées.
    within first("[data-testid=activity-day]") do
      assert_selector "[data-testid=wrapup-project-star]", count: 1
      assert_equal "Verger de Yvoir", page.all("[data-testid=wrapup-project-pill]").first.text.strip
      assert_no_selector "[data-testid=wrapup-project-pill][data-pole=academy] [data-testid=wrapup-project-star]"
    end
  end

  test "les personnes actives montrent leurs visages, et chaque ligne son icône" do
    sign_in_as @user
    visit activity_feed_path
    assert_selector "[data-testid=activity-day]", wait: SERVER_WAIT

    assert_selector "[data-testid=activity-actor-avatars]", minimum: 1
    faces = page.evaluate_script(
      "document.querySelectorAll('[data-testid=activity-actor-avatars] span[title]').length"
    )
    assert_operator faces, :>=, 2, "deux personnes ont bougé aujourd'hui — on voit deux visages"

    glyphs = page.evaluate_script(
      "document.querySelectorAll('[data-testid=wrapup-item-icon] svg').length"
    )
    rows = page.evaluate_script("document.querySelectorAll('[data-testid=wrapup-item]').length")
    assert_equal rows, glyphs, "une icône par ligne, aucun trou"
  end
end
