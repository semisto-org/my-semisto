require "application_system_test_case"

# #1018 (ISC-856 / ISC-857) — le parcours réel : depuis la page de l'outil
# « Formation », un membre du projet SANS grant ouvre les Emails, filtre, puis
# renvoie une confirmation depuis l'inscription et la voit apparaître dans le
# journal, marquée « À la main ».
#
# Ce que ce banc mesure et que l'intégration ne peut pas voir : la porte est
# CLIQUABLE là où elle est, la confirmation du renvoi s'affiche RÉELLEMENT (un
# `turbo_confirm` qui ne se déclenche pas laisse partir l'email sans qu'on l'ait
# voulu), et à 390 px le journal et la matrice défilent DANS leur cadre — la
# page, elle, ne défile jamais latéralement. En HTML seul, un tableau trop large
# et un tableau contenu se ressemblent parfaitement.
class TrainingEmailsSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:two)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub) { |m| m.role = "member" }
    @user.memberships.where.not(hub_id: @hub.id).delete_all

    @type = @hub.training_types.create!(name: "Cursus")
    @activity = Project.create!(hub: @hub, name: "Forêt-jardin 2026", kind: "academy",
                                academy_status: "confirmed", registration_mode: "closed",
                                creator: @user, access: "all_access", training_type: @type)
    @activity.project_memberships.find_or_create_by!(user: @user)
    # Sans `name:`, l'outil prend le nom RÉEL du hub (« Formation ») : le fil
    # d'Ariane des captures dit donc « Projet › Formation », comme en prod.
    @list = @activity.install_tool!(kind: "participant_list", creator: @user).root_recording

    @seance = Recording.compose!(bucket: @activity, creator: @user,
      recordable: ScheduleEntry.new(starts_at: 3.weeks.from_now.change(hour: 9),
                                    ends_at: 3.weeks.from_now.change(hour: 17) + 1.day),
      title: "Week-end 1").recordable

    @ada = inscrire!("Ada")
    @bruno = inscrire!("Bruno")
    @chloe = inscrire!("Chloé")

    AcademyEmailDelivery.create!(participant: @ada.recordable, kind: "confirmation",
                                 sent_at: Time.zone.local(2026, 8, 1, 9, 15))
    AcademyEmailDelivery.create!(participant: @ada.recordable, kind: "reminder",
                                 schedule_entry: @seance, sent_at: Time.zone.local(2026, 8, 20, 8, 0))
    AcademyEmailDelivery.create!(participant: @bruno.recordable, kind: "confirmation",
                                 sent_at: Time.zone.local(2026, 8, 2, 10, 30))
    AcademyEmailDelivery.create!(participant: @bruno.recordable, kind: "payment_link", manual: true,
                                 sent_at: Time.zone.local(2026, 8, 25, 16, 5))
  end

  test "depuis l'outil, la porte « Emails » mène au journal, et le filtre par participant l'affine" do
    sign_in_as @user
    visit participant_list_path(@list)

    assert_selector "[data-testid=open-emails]", wait: ATTENTE_SERVEUR
    assert_equal "4", find("[data-testid=emails-door-count]").text,
      "la porte annonce le nombre d'envois DÉJÀ faits pour cette formation"

    js_click "[data-testid=open-emails]"
    assert_selector "[data-testid=emails-journal]", wait: ATTENTE_SERVEUR
    assert_equal 4, all("[data-testid=email-row]").size
    # La matrice est là, et elle dit que Chloé n'a jamais rien reçu.
    assert_selector "[data-testid=emails-matrix]"
    assert_equal 3, all("[data-testid=matrix-row]").size
    # …et « ce qui va partir » annonce les trois dates de la séance à venir.
    assert_selector "[data-testid=upcoming-row]", count: 1

    screenshot_fullpage("emails-formation")

    # LE FILTRE — on ne garde qu'Ada : deux lignes, plus celle de Bruno.
    find("[data-testid=filter-participant]").select("Ada MARTIN")
    js_click "[data-testid=filter-submit]"
    assert_selector "[data-testid=emails-shown]", wait: ATTENTE_SERVEUR
    assert_equal 2, all("[data-testid=email-row]").size
    within("[data-testid=emails-journal]") { assert_no_text "Bruno MARTIN" }
    # La matrice, elle, ne suit PAS le filtre : elle dit toujours ce que chacun a
    # reçu — Bruno y garde sa coche de confirmation.
    assert_equal 3, all("[data-testid=matrix-row]").size
    within("[data-testid=emails-matrix]") { assert_text "Bruno MARTIN" }
  end

  test "renvoyer la confirmation depuis l'inscription la fait apparaître dans le journal" do
    sign_in_as @user
    visit edit_participant_path(@chloe)

    assert_selector "[data-testid=registration-emails]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=registration-emails-none]"
    attendre_turbo!

    # La confirmation NOMME le destinataire ET son adresse : c'est la dernière
    # chose qu'on lit avant qu'un vrai email parte.
    # `js_click` plutôt que `.click` : il vérifie d'abord le hit-testing réel (le
    # dock du bas recouvre volontiers un bouton en pied de page long), puis
    # clique. Un clic avalé ne fait pas de boîte, et le banc accuserait alors le
    # `turbo-confirm` au lieu du bouton inatteignable.
    message = accept_confirm { js_click "[data-testid=resend-confirmation]" }
    assert_includes message, "Chloé MARTIN"
    assert_includes message, "chloe@example.com"

    assert_selector "[data-testid=registration-email-row]", wait: ATTENTE_SERVEUR
    assert_text "Confirmation d'inscription"
    screenshot_fullpage("emails-inscription")

    js_click "[data-testid=open-emails-journal]"
    assert_selector "[data-testid=emails-journal]", wait: ATTENTE_SERVEUR
    # Le renvoi est EN TÊTE (le plus récent) et porte la marque « À la main ».
    premiere = first("[data-testid=email-row]")
    assert_includes premiere.text, "Chloé MARTIN"
    assert_equal I18n.t("training.emails.manual"), premiere.find("[data-testid=email-origin]").text
  end

  test "à 390 px, le journal et la matrice défilent dans leur cadre — jamais la page" do
    sign_in_as @user
    visit participant_list_emails_path(@list)
    assert_selector "[data-testid=emails-journal]", wait: ATTENTE_SERVEUR

    en_mobile do |largeur|
      assert_equal 390, largeur, "l'émulation CDP a bien pris (resize_window, lui, ment)"
      assert_selector "[data-testid=email-row]", minimum: 4

      mesures = page.evaluate_script(<<~JS)
        (() => {
          const doc = document.documentElement
          const journal = document.querySelector("[data-testid=emails-journal]").closest("div")
          const matrice = document.querySelector("[data-testid=emails-matrix]").closest("div")
          return {
            pageDeborde: doc.scrollWidth > doc.clientWidth + 1,
            journalDefile: journal.scrollWidth > journal.clientWidth,
            matriceDefile: matrice.scrollWidth > matrice.clientWidth,
            defilementJournal: getComputedStyle(journal).overflowX,
            defilementMatrice: getComputedStyle(matrice).overflowX
          }
        })()
      JS

      assert_not mesures["pageDeborde"], "la sous-page Emails déborde horizontalement à 390 px"
      assert_equal 0, page.evaluate_script("window.scrollX")
      assert_equal "auto", mesures["defilementJournal"]
      assert_equal "auto", mesures["defilementMatrice"]
      assert mesures["journalDefile"],
        "le journal doit RÉELLEMENT dépasser son cadre à 390 px — sinon la sonde ne prouve rien"
      assert mesures["matriceDefile"],
        "la matrice doit RÉELLEMENT dépasser son cadre à 390 px — sinon la sonde ne prouve rien"

      # La capture MOBILE est prise sous l'émulation, à 390 px pour de vrai :
      # `screenshot_fullpage` passe par `resize_to`, qui ne descend pas sous
      # 500 px sur cette machine et rendrait une image qui ment sur sa largeur.
      dir = Rails.root.join("tmp", "screenshots")
      FileUtils.mkdir_p(dir)
      page.save_screenshot(dir.join("emails-formation-mobile390.png").to_s)
    end
  end

  private

  # C'est TURBO qui intercepte `data-turbo-confirm`. Tant que son module n'est
  # pas chargé, le formulaire part NATIVEMENT : aucune boîte ne s'ouvre, l'email
  # est envoyé sans qu'on ait confirmé, et le banc rougit sur un
  # `Capybara::ModalNotFound` qui n'accuse pas le bon coupable. Mesuré ici : sur
  # trois passages, un s'est cliqué avant le chargement du module.
  def attendre_turbo!
    attendre_en_base!("Turbo n'a jamais fini de charger") { page.evaluate_script("!!window.Turbo") }
  end

  def inscrire!(prenom)
    contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Martin",
                                    email: "#{prenom.parameterize}@example.com")
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, status: "confirmed", source: "manual"),
      title: contact.display_name)
  end
end
