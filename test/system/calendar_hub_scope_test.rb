require "application_system_test_case"

# #1171 (ISC-1077→1079) — le calendrier du hub, vu par un compte membre d'UN SEUL
# projet. C'est le lecteur de l'issue : « un stagiaire ne va voir que les
# événements du projet sur lequel il est en stage, et donc il n'y a quasi rien
# dans son calendrier ».
#
# Ce que ce banc prouve et que l'intégration ne peut pas : que les deux habits se
# DISTINGUENT À L'ÉCRAN. On ne regarde pas une capture — on lit les couleurs
# CALCULÉES de la puce qui me concerne et de celle qui ne me concerne pas, et on
# exige qu'elles diffèrent. Un marquage qui ne changerait rien au rendu ne
# marquerait rien, et aucune assertion de DOM ne le dirait.
class CalendarHubScopeSystemTest < ApplicationSystemTestCase
  setup do
    @stagiaire = users(:two)
    @patron    = users(:one)
    @hub       = hubs(:wallonie)
    @stagiaire.memberships.where.not(hub_id: @hub.id).delete_all
    @stagiaire.update!(full_name: "Lou Stagiaire")

    @sien = projet("Stage maraichage")
    @sien.project_memberships.find_or_create_by!(user: @stagiaire)
    @collectif = projet("Cursus 2026-2027")

    @jour = Date.current.beginning_of_month + 14
    evenement(@collectif, "Weekly Academy", @jour.to_time.change(hour: 9, min: 30),
              participants: [ @stagiaire ])
    evenement(@collectif, "Comite de pilotage", @jour.to_time.change(hour: 14))
    evenement(@sien, "Taille des fruitiers", @jour.to_time.change(hour: 17))
  end

  def projet(nom)
    p = Project.create!(hub: @hub, name: nom, kind: "circle", access: "invite_only", creator: @patron)
    p.install_tool!(kind: "schedule", name: "Calendrier", creator: @patron)
    p
  end

  def evenement(projet, titre, debut, participants: [])
    rec = Recording.compose!(bucket: projet, creator: @patron,
                             parent: projet.tools.find_by(kind: "schedule").root_recording,
                             recordable: ScheduleEntry.new(starts_at: debut, ends_at: debut + 1.hour),
                             title: titre)
    participants.each { |u| rec.recordable.participants << u }
    rec
  end

  # Le clic de la barre d'outils, en clic DOM plutôt qu'en clic natif Selenium.
  #
  # Mesuré le 2026-09-12 sur ce banc : `Capybara#click` sur les liens de cette
  # barre ne dispatche AUCUN événement — un écouteur `click` posé en capture sur
  # `document` ne voit rien passer, l'URL ne bouge pas, la console reste muette,
  # et Selenium ne lève pourtant pas « element click intercepted » (le hit-test
  # au centre de l'ancre rend bien l'ancre). Ce n'est PAS l'application : `Turbo`
  # est chargé, `Turbo.session.drive` vaut `true`, et un clic DOM sur LA MÊME
  # ancre navigue correctement — c'est ce que fait cette méthode. On exerce donc
  # le vrai lien, avec son vrai `href` et la vraie interception Turbo ; seule la
  # couche « souris du pilote » est court-circuitée.
  #
  # #1350 — C'EST `js_click`, mot pour mot. Le socle sait viser par le texte
  # depuis #1094 ; la copie locale n'ajoutait que l'absence de la reprise (#1344)
  # et du garde de hit-testing (#1073).
  def cliquer_commande(libelle)
    js_click("a", text: libelle, wait: ATTENTE_SERVEUR)
  end

  # ISC-1409 (#1331) — l'infobulle de la puce ne répète plus le seul titre : elle
  # dit « Projet · HH:MM · Titre ». On y CHERCHE donc le titre (`title*=`) au lieu
  # de l'y exiger seul, sinon chaque banc du calendrier se casserait sur une
  # infobulle devenue plus riche.
  def puce(titre)
    find("[data-testid=cal-event][title*='#{titre}']", wait: ATTENTE_SERVEUR)
  end

  test "le calendrier du hub montre le collectif, et distingue ce qui me concerne" do
    sign_in_as @stagiaire
    visit calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)

    # ISC-1077 — l'événement d'un projet dont le stagiaire n'est PAS membre est là.
    assert_selector "[data-testid=cal-event]", count: 3, wait: ATTENTE_SERVEUR
    assert_text "Weekly Academy"
    assert_text "Comite de pilotage"

    # ISC-1078 — le marqueur est sur le mien, et sur lui seul. ISC-1407 (#1331) :
    # ce marqueur n'est plus une PASTILLE dans la case — anneau + fond + pastille
    # saturaient un mois où presque tout est à moi — mais l'attribut `data-mine`,
    # doublé de l'infobulle. La pastille, elle, reste sur les bandeaux.
    assert_equal "true", puce("Weekly Academy")[:"data-mine"],
      "l'événement où je participe se déclare mien"
    assert_match(/Vous y participez/, puce("Weekly Academy")[:title],
      "et le dit à qui survole comme à qui écoute")
    assert_equal "false", puce("Comite de pilotage")[:"data-mine"]
    assert_no_selector "[data-testid=cal-event] [data-testid=cal-event-mine]"

    # ISC-1078 — et les deux habits ne se ressemblent pas, PEINTS.
    couleurs = page.evaluate_script(<<~JS)
      (() => {
        const puce = (t) => document.querySelector(`[data-testid=cal-event][title*="${t}"]`)
        const lire = (n) => ({
          fond: getComputedStyle(n).backgroundColor,
          encre: getComputedStyle(n.querySelector("[data-testid=cal-event-title]")).color
        })
        return { mienne: lire(puce("Weekly Academy")), autrui: lire(puce("Comite de pilotage")) }
      })()
    JS
    assert_not_equal couleurs["autrui"]["fond"], couleurs["mienne"]["fond"],
      "le fond distingue les deux (#{couleurs.inspect})"
    assert_not_equal couleurs["autrui"]["encre"], couleurs["mienne"]["encre"],
      "l'encre du titre distingue les deux (#{couleurs.inspect})"

    # ISC-1079 — « Ce qui me concerne » ne laisse que les miens, tous projets
    # confondus : « Weekly Academy » vient d'un projet dont je ne suis PAS membre,
    # « Taille des fruitiers » vient du mien mais je n'y participe pas. Le filtre
    # trie sur la participation, plus sur l'appartenance.
    cliquer_commande("Ce qui me concerne")
    assert_current_path(/scope=mine/, url: true, wait: ATTENTE_SERVEUR)
    assert_selector "[data-testid=cal-event]", count: 1, wait: ATTENTE_SERVEUR
    assert_text "Weekly Academy"
    assert_no_text "Comite de pilotage"
    assert_no_text "Taille des fruitiers"

    cliquer_commande("Tout le collectif")
    assert_selector "[data-testid=cal-event]", count: 3, wait: ATTENTE_SERVEUR
  end
end
