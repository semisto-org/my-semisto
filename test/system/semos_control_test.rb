require "application_system_test_case"

# Le contrôle nocturne des Semos (ISC-1610) dans un vrai navigateur : la
# section « À relire » de Finances › Semos (valider, écarter avec un mot), et ce
# que « Mes Semos » dit à la personne dont une ligne attend. Captures desktop
# + mobile.
class SemosControlSystemTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  include FinancioTestHelper

  setup do
    travel_to Time.zone.local(2026, 10, 16, 9, 0)
    @admin = users(:two) # un seul hub : la Wallonie, sans choix à poser
    @hub = hubs(:wallonie)
    @hub.ensure_default_structure!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @member = members(:one_member)
    @member.user.update!(first_name: "Léa", last_name: "Dubois")
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    project = Project.create!(hub: @hub, name: "Jardin de l'école", kind: "circle", creator: @admin, time_tracking_enabled: true)
    [ [ 14, Date.new(2026, 10, 14), "Plantation" ], [ 3, Date.new(2026, 10, 13), "Taille" ], [ 3, Date.new(2026, 10, 13), "Taille" ] ].each do |hours, day, text|
      Recording.compose!(bucket: project, creator: @member.user, parent: nil, title: "temps",
                         recordable: Timesheet.new(user: @member.user, hours: hours, billable: false, worked_on: day, description: text))
    end
    Semos::Control.run!(on: Date.current)
    financio_grant!(@admin, @hub)
  end

  teardown { travel_back }

  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  def cliquer(element) = element.execute_script("this.click()")

  # Le champ est contrôlé par React : la valeur passe par le setter natif, puis
  # l'événement que React écoute.
  def ecrire(champ, texte)
    champ.execute_script(<<~JS, texte)
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value").set.call(this, arguments[0])
      this.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end

  test "Finances › Semos : relire, valider, écarter avec un mot" do
    sign_in_as @admin
    visit financio_semos_path
    assert_selector "[data-testid=finances-semos-flag]", count: 2, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=finances-semos-flag]", text: "au-delà de 12 h dans une journée"
    assert_selector "[data-testid=finances-semos-flag]", text: "La même ligne existe déjà"
    freeze_animations
    screenshot_fullpage "financio-semos-a-relire"

    # Les captures émulent un téléphone puis rendent la main : on repart d'un
    # écran frais pour les gestes.
    visit financio_semos_path
    assert_selector "[data-testid=finances-semos-flag]", count: 2, wait: ATTENTE_SERVEUR
    # Sous `travel_to`, ni le clic ni la frappe natifs de Selenium n'atteignent
    # la page v2 (aucun pointerdown, mesuré) : les gestes passent par le DOM,
    # qui déclenche les mêmes gestionnaires React.
    cliquer(first("[data-testid=finances-semos-flag-clear]"))
    assert_selector "[data-testid=finances-semos-flag]", count: 1, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=finances-semos-flag-reviewed]", count: 1
    assert_selector "[data-testid=finances-semos-status]", text: "Ligne validée", visible: :all
    within("[data-testid=finances-semos-flag]") do
      cliquer(find("[data-testid=finances-semos-flag-reject]"))
      ecrire(find_field("Un mot pour la personne"), "Deux fois la même taille ? Je t'appelle.")
      cliquer(find("[data-testid=finances-semos-flag-reject-submit]"))
    end
    assert_selector "[data-testid=finances-semos-status]", text: "Ligne écartée", visible: :all, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=finances-semos-flags-empty]"
    assert_selector "[data-testid=finances-semos-flag-reviewed]", count: 2
    freeze_animations
    screenshot_fullpage "financio-semos-decisions"
  end

  # Le serveur vit au 16 octobre 2026 (travel_to), le navigateur à la vraie
  # date. Le cookie du portail expire 30 jours après la connexion : posé sous
  # travel_to, il expirait le 15 novembre 2026, et Chrome le jetait dès qu'on
  # dépassait cette date. On se connecte donc à la vraie date, puis on revient
  # au jour du décor pour lire l'écran.
  def se_connecter_au_portail(member)
    jour_du_decor = Time.current
    travel_back
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(member))
    assert_no_current_path %r{/login}
  ensure
    travel_to jour_du_decor
  end

  test "« Mes Semos » dit ce qui attend une relecture" do
    se_connecter_au_portail @member
    visit my_semisto_semos_path
    assert_selector "[data-testid=semos-held]", text: "17 Semos attendent une relecture"
    freeze_animations
    screenshot_responsive "my-semisto-semos-en-relecture"
  end
end
