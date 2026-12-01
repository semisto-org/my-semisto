require "application_system_test_case"

# #1017 (ISC-854 / ISC-855) — le parcours réel : depuis la page de l'outil
# « Formation », un membre du projet SANS grant ouvre le Bilan et lit le solde.
#
# Ce que ce banc mesure et que l'intégration ne peut pas voir : la porte est
# CLIQUABLE là où elle est (pas recouverte), et à 390 px les tableaux défilent
# DANS leur cadre — la page, elle, ne défile jamais latéralement. Le second point
# est la seule façon de prouver un `overflow-x-auto` : en HTML, un tableau trop
# large et un tableau contenu se ressemblent parfaitement.
class TrainingFinancesSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:two)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub) { |m| m.role = "member" }
    @user.memberships.where.not(hub_id: @hub.id).delete_all

    @activity = Project.create!(hub: @hub, name: "Forêt-jardin 2026", kind: "academy",
                                academy_status: "confirmed", registration_mode: "closed",
                                creator: @user, access: "all_access")
    @activity.project_memberships.find_or_create_by!(user: @user)
    # Sans `name:`, l'outil prend le nom RÉEL du hub (« Formation ») : le fil
    # d'Ariane des captures dit donc « Projet › Formation », comme en prod.
    @list = @activity.install_tool!(kind: "participant_list", creator: @user).root_recording
    tarif = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 30_000),
      title: "Plein tarif").recordable

    [ [ "Ada", 30_000 ], [ "Bruno", 10_000 ], [ "Chloé", 0 ] ].each do |prenom, paye|
      contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Martin",
                                      email: "#{prenom.parameterize}@example.com")
      rec = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
        recordable: Participant.new(contact: contact, status: "confirmed", source: "manual",
                                    participant_category: tarif), title: contact.display_name)
      rec.recordable.payments.create!(amount_cents: paye, status: "paid", kind: "full",
                                      paid_at: Time.zone.local(2026, 8, 25, 10)) if paye.positive?
    end

    @hub.revenues.create!(name: "Subside régional", amount_excl_vat_euros: "500", vat_rate: "0",
                          payment_method: "bank_transfer", status: "received",
                          received_at: Date.new(2026, 8, 12), project: @activity)
    autre = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user, access: "all_access")
    @hub.expenses.create!(name: "Location de la salle", amount_excl_vat_euros: "600", vat_rate: "0",
                          payment_type: "bank_transfer", status: "paid", category: "Logistique",
                          invoice_date: Date.new(2026, 8, 20),
                          allocations_attributes: [ { project_id: @activity.id, amount_euros: "200" },
                                                    { project_id: autre.id, amount_euros: "400" } ])
  end

  test "depuis l'outil, la porte « Bilan » mène au solde net de la formation" do
    sign_in_as @user
    visit participant_list_path(@list)

    assert_selector "[data-testid=open-finances]", wait: ATTENTE_SERVEUR
    assert_equal "700,00 €", find("[data-testid=finances-door-net]").text,
      "la porte annonce le SOLDE, pas l'encaissé : 400 encaissés + 500 de subside − 200 de dépense"

    js_click "[data-testid=open-finances]"
    assert_selector "[data-testid=training-finances-summary]", wait: ATTENTE_SERVEUR
    assert_equal "400,00 €", find("[data-testid=finances-collected]").text
    assert_equal "500,00 €", find("[data-testid=finances-other-revenue]").text
    assert_equal "200,00 €", find("[data-testid=finances-expenses-total]").text
    assert_equal "700,00 €", find("[data-testid=finances-net]").text
    assert_equal "500,00 €", find("[data-testid=finances-outstanding]").text
    # Le premier de la liste est celui qui doit le plus.
    assert_equal "Chloé MARTIN", first("[data-testid=finance-registration-row] td a").text

    screenshot_fullpage("bilan-formation")
  end

  test "à 390 px, les tableaux défilent dans leur cadre — jamais la page" do
    sign_in_as @user
    visit participant_list_finances_path(@list)
    assert_selector "[data-testid=finances-registrations]", wait: ATTENTE_SERVEUR

    en_mobile do |largeur|
      assert_equal 390, largeur, "l'émulation CDP a bien pris (resize_window, lui, ment)"
      assert_selector "[data-testid=finance-registration-row]", minimum: 3

      mesures = page.evaluate_script(<<~JS)
        (() => {
          const doc = document.documentElement
          const cadre = document.querySelector("[data-testid=finances-registrations]").closest("div")
          return {
            pageDeborde: doc.scrollWidth > doc.clientWidth + 1,
            cadreDefile: cadre.scrollWidth > cadre.clientWidth,
            defilement: getComputedStyle(cadre).overflowX
          }
        })()
      JS

      assert_not mesures["pageDeborde"], "le Bilan déborde horizontalement à 390 px"
      assert_equal 0, page.evaluate_script("window.scrollX")
      assert_equal "auto", mesures["defilement"]
      assert mesures["cadreDefile"],
        "le tableau doit RÉELLEMENT dépasser son cadre à 390 px — sinon la sonde ne prouve rien"

      # La capture MOBILE est prise sous l'émulation, à 390 px pour de vrai :
      # `screenshot_fullpage` passe par `resize_to`, qui ne descend pas sous
      # 500 px sur cette machine et rendrait une image qui ment sur sa largeur.
      dir = Rails.root.join("tmp", "screenshots")
      FileUtils.mkdir_p(dir)
      page.save_screenshot(dir.join("bilan-formation-mobile390.png").to_s)
    end
  end
end
