require "test_helper"

# #1258 — DANS UN CHAT ET DANS UN PING, TOUS LES LIENS S'OUVRENT À CÔTÉ.
#
# Michael, le 2026-09-16 : « Liens dans les chats et pings : toujours les ouvrir
# dans un nouvel onglet (liens internes et externes). » On est en conversation :
# cliquer un lien ne doit pas emporter le fil.
#
# Le trou était invisible parce que la moitié du travail était faite. Le chemin
# TEXTE BRUT (`chat_body` → `lien_html`) posait déjà `target` et `rel` sur les
# URL qu'il détecte lui-même ; le corps RICHE (`rich_body`, ActionText, écrit
# dans Lexxy depuis #597) était injecté tel quel, et les `<a>` produits par la
# commande « lien » de la barre n'avaient ni l'un ni l'autre. Le même geste
# donnait donc deux comportements, selon comment le message avait été écrit — et
# sur un lien INTERNE c'était pire que « la page change » : sans `target`, Turbo
# Drive interceptait la visite et remplaçait le fil sans même un chargement.
class ChatRichLinksTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper
  include ChatFormattingHelper
  include ChatEditorHelper
  include ActionView::Helpers::OutputSafetyHelper
  include ActionView::Helpers::TagHelper

  # Le lien EXTERNE et le lien INTERNE de toute cette série. L'hôte interne est
  # celui que la configuration de test déclare (`config.action_mailer
  # .default_url_options`, `example.com`) : c'est lui que le helper reconnaît,
  # en requête comme hors requête — c'est-à-dire aussi dans le rendu diffusé.
  EXTERNE = "https://semisto.org/a?b=1&c=2".freeze
  INTERNE_ABSOLU = "https://example.com/projects/7".freeze
  INTERNE_RELATIF = "/projects/7".freeze

  setup do
    @auteur = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @auteur
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @auteur)
    [ @auteur, @autre ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @recording = @project.install_tool!(kind: "campfire", name: "Salon", creator: @auteur).root_recording
    @campfire = @recording.recordable
    @conv = PingConversation.one_on_one(hub: @hub, users: [ @auteur, @autre ])
  end

  # ── Les deux surfaces, le même contrat ─────────────────────────────────────
  #
  # Chaque surface sait poser une ligne riche et retrouver SON corps dans le fil
  # rendu ; tout le reste de ce fichier est écrit une fois et joué deux fois.
  #
  # Le corps est retrouvé par l'ANCRE de sa ligne, jamais par « le dernier
  # `[data-testid]` de la page » : le fil est en `column-reverse` et le DOM
  # range donc le plus récent EN PREMIER — une sonde positionnelle lirait la
  # mauvaise ligne dès qu'il y en a deux.

  def surfaces
    [
      [ "chat", ->(html) { corps_chat(poser_ligne(html)) } ],
      [ "ping", ->(html) { corps_ping(poser_message(html)) } ]
    ]
  end

  def poser_ligne(html) = @campfire.lines.create!(creator: @auteur, rich_body: html)
  def poser_message(html) = @conv.ping_messages.create!(creator: @auteur, rich_body: html)

  def corps_chat(ligne)
    get messagerie_salon_path(@recording)
    assert_response :success
    corps(response.body, "##{ActionView::RecordIdentifier.dom_id(ligne)}", "campfire-line-body")
  end

  def corps_ping(message)
    get messagerie_ping_path(@conv)
    assert_response :success
    corps(response.body, "##{message.dom_id}", "ping-message-body")
  end

  def corps(html, ancre, testid)
    ligne = Nokogiri::HTML4(html).css(ancre).first

    assert ligne, "la ligne #{ancre} doit être rendue"
    ligne.css("[data-testid=#{testid}]").first
  end

  def lien(corps, href) = corps.css("a").find { |a| a["href"] == href }

  # ── ISC-1288/1289 — le lien EXTERNE ────────────────────────────────────────

  test "un lien externe d'un corps riche s'ouvre à côté, en noopener nofollow" do
    surfaces.each do |nom, rendre|
      a = lien(rendre.call(%(<div>voir <a href="#{ERB::Util.html_escape(EXTERNE)}">le site</a></div>)), EXTERNE)

      assert a, "#{nom} : le lien doit être rendu"
      assert_equal "_blank", a["target"], "#{nom} : le fil ne doit pas être emporté"
      assert_includes a["rel"].to_s.split, "noopener",
        "#{nom} : une page ouverte en _blank ne doit jamais garder la main sur l'onglet d'origine"
      assert_includes a["rel"].to_s.split, "nofollow", "#{nom} : même règle que le chemin texte brut"
    end
  end

  # ── ISC-1288/1289 — le lien INTERNE ────────────────────────────────────────
  #
  # C'est le cas demandé explicitement, et c'est celui qui coûtait le plus cher :
  # sans `target`, Turbo Drive intercepte la visite et remplace le fil. Deux
  # formes, parce que l'éditeur produit les deux : l'adresse complète (un
  # collage depuis la barre du navigateur) et le chemin nu.

  test "un lien interne s'ouvre à côté LUI AUSSI, et sans nofollow" do
    [ INTERNE_ABSOLU, INTERNE_RELATIF ].each do |href|
      surfaces.each do |nom, rendre|
        a = lien(rendre.call(%(<div>la <a href="#{href}">tâche</a></div>)), href)

        assert a, "#{nom} : le lien interne #{href} doit être rendu"
        assert_equal "_blank", a["target"], "#{nom} : #{href} — demandé explicitement par Michael"
        assert_includes a["rel"].to_s.split, "noopener", "#{nom} : #{href}"
        assert_not_includes a["rel"].to_s.split, "nofollow",
          "#{nom} : #{href} — `nofollow` n'a aucun sens sur une page de Terranova"
      end
    end
  end

  # Turbo Drive n'a rien à intercepter : un lien qui porte `target` sort de son
  # périmètre (c'est la règle de Turbo, pas une astuce). Le test le CONSTATE sur
  # le HTML servi plutôt que de le supposer — et la contre-épreuve du fil qui
  # reste en place vit au banc système (`test/system/chat_rich_link_test.rb`).
  test "aucun lien de corps riche ne reste à la portée de Turbo Drive" do
    surfaces.each do |nom, rendre|
      corps = rendre.call(%(<div><a href="#{INTERNE_RELATIF}">tâche</a> et <a href="#{ERB::Util.html_escape(EXTERNE)}">dehors</a></div>))

      assert_equal 2, corps.css("a").size, "#{nom} : les deux liens sont rendus"
      corps.css("a").each do |a|
        assert_equal "_blank", a["target"], "#{nom} : #{a['href']} serait intercepté par Turbo Drive"
      end
    end
  end

  # ── ISC-1290 — la @mention garde sa navigation ─────────────────────────────
  #
  # C'est VOULU, pas oublié. Une @mention n'est pas un lien de conversation :
  # c'est une personne, et la suivre est une navigation ordinaire. Aujourd'hui le
  # typeahead insère du TEXTE (`mentions/_prompt`, `insert-editable-text`), donc
  # aucun `<a>` de mention n'existe en base ; ce test fige la règle pour le jour
  # où l'un d'eux en produira un.

  test "une @mention rendue en lien garde la navigation normale" do
    surfaces.each do |nom, rendre|
      a = lien(rendre.call(%(<div>salut <a class="mention" href="/users/3">@Marie</a></div>)), "/users/3")

      assert a, "#{nom} : la mention doit être rendue"
      assert_nil a["target"], "#{nom} : une mention n'est pas un lien de conversation"
    end
  end

  # ── ISC-1290 — la pièce jointe, elle, s'ouvre à côté ───────────────────────

  test "une pièce jointe rendue en lien s'ouvre dans un nouvel onglet" do
    surfaces.each do |nom, rendre|
      a = lien(rendre.call(%(<div><a href="/rails/active_storage/blobs/abc/plan.pdf">plan.pdf</a></div>)), "/rails/active_storage/blobs/abc/plan.pdf")

      assert a, "#{nom} : le lien de pièce jointe doit être rendu"
      assert_equal "_blank", a["target"], "#{nom} : comme le reste"
    end
  end

  # ── ISC-1286 — au RENDU, jamais en base ────────────────────────────────────

  test "le HTML stocké n'est pas réécrit" do
    ligne = poser_ligne(%(<div><a href="#{ERB::Util.html_escape(EXTERNE)}">le site</a></div>))
    message = poser_message(%(<div><a href="#{ERB::Util.html_escape(EXTERNE)}">le site</a></div>))
    corps_chat(ligne)
    corps_ping(message)

    [ [ "chat", ligne ], [ "ping", message ] ].each do |nom, record|
      stocke = record.reload.rich_body.body.to_html

      assert_not_includes stocke, "target=", "#{nom} : les attributs de rendu n'ont rien à faire en base"
      assert_not_includes stocke, "noopener", "#{nom} : le HTML stocké reste celui de l'auteur"
    end
  end

  # …et c'est ce HTML d'origine qu'on réinjecte dans l'éditeur. Sans ce critère,
  # les attributs de rendu reviendraient en base au premier enregistrement.
  test "l'édition réinjecte le HTML d'origine, sans target ni rel" do
    ligne = poser_ligne(%(<div><a href="#{ERB::Util.html_escape(EXTERNE)}">le site</a></div>))
    message = poser_message(%(<div><a href="#{ERB::Util.html_escape(EXTERNE)}">le site</a></div>))

    [ [ "chat", ligne ], [ "ping", message ] ].each do |nom, record|
      rendu = chat_edit_prefill(record).to_s

      assert_includes rendu, "href", "#{nom} : le lien est bien là"
      assert_not_includes rendu, "_blank", "#{nom} : l'éditeur ne doit pas recevoir les attributs de rendu"
      assert_not_includes rendu, "noopener", "#{nom} : idem"
    end
  end

  # ── ISC-1287 — la DIFFUSION porte les mêmes attributs ──────────────────────
  #
  # C'est la raison d'être du choix « helper serveur » : le HTML d'une ligne est
  # rendu UNE FOIS, hors requête, pour tous les abonnés. Un contrôleur Stimulus
  # aurait laissé ce chemin-là sans attributs (ou obligé à les reposer deux
  # fois). On lit ici ce qui part sur le fil, pas ce que rend la page.

  test "la ligne DIFFUSÉE porte les mêmes attributs que celle du chargement" do
    diffusions = capturer_diffusions(@campfire) do
      poser_ligne(%(<div><a href="#{ERB::Util.html_escape(EXTERNE)}">dehors</a> et <a href="#{INTERNE_RELATIF}">dedans</a></div>))
    end

    corps = Nokogiri::HTML4(diffusions).css("[data-testid=campfire-line-body]").first

    assert corps, "la diffusion doit porter le corps de la ligne"
    assert_equal "_blank", lien(corps, EXTERNE)["target"], "le lien externe diffusé"
    assert_equal "_blank", lien(corps, INTERNE_RELATIF)["target"], "le lien interne diffusé"
    assert_includes lien(corps, INTERNE_RELATIF)["rel"].to_s.split, "noopener"
  end

  test "le message de ping DIFFUSÉ porte les mêmes attributs" do
    diffusions = capturer_diffusions(@conv) do
      poser_message(%(<div><a href="#{ERB::Util.html_escape(EXTERNE)}">dehors</a></div>))
    end

    corps = Nokogiri::HTML4(diffusions).css("[data-testid=ping-message-body]").first

    assert corps, "la diffusion doit porter le corps du message"
    assert_equal "_blank", lien(corps, EXTERNE)["target"]
  end

  # Une ligne MODIFIÉE se rend de la même façon — le chemin de l'édition en place
  # rejoue le même partiel, mais rien ne le garantissait par écrit.
  test "une ligne modifiée rend ses liens de la même façon" do
    ligne = poser_ligne("<div>rien d'abord</div>")
    ligne.update!(rich_body: %(<div><a href="#{ERB::Util.html_escape(EXTERNE)}">le site</a></div>))

    assert_equal "_blank", lien(corps_chat(ligne), EXTERNE)["target"]
  end

  # ── ISC-1288 — non-régression du chemin TEXTE BRUT ─────────────────────────
  #
  # `lien_html` n'a pas bougé d'un caractère, et ses tests (`chat_formatting_test`)
  # passent sans modification. On le reconstate ici au niveau de l'écran, parce
  # que c'est l'écran qui mélange les deux chemins : un salon porte des lignes
  # riches ET des lignes anciennes.

  test "une ligne en texte brut garde exactement son comportement" do
    ligne = @campfire.lines.create!(creator: @auteur, body: "voir #{EXTERNE} merci")
    a = corps_chat(ligne).css("a").first

    assert a, "le texte brut détecte toujours son URL tout seul"
    assert_equal EXTERNE, a["href"]
    assert_equal EXTERNE, a.text, "le texte du lien reste DÉSÉCHAPPÉ (le piège de lien_html)"
    assert_equal "_blank", a["target"]
    assert_equal "noopener nofollow", a["rel"]
  end

  # ── ISC-1291 — ça ne coûte rien ────────────────────────────────────────────
  #
  # Un corps SANS lien ne paie aucune analyse HTML : le helper sort sur un test
  # de chaîne avant tout parsing. Prouvé en piégeant le parseur — s'il est
  # appelé, le test tombe.

  test "un corps riche sans lien ne parse rien du tout, un corps à lien parse une fois" do
    sans = poser_ligne("<div>on enfourne à 9h, <strong>sans lien</strong></div>")
    avec = poser_ligne(%(<div>et <a href="#{INTERNE_RELATIF}">la tâche</a></div>))

    rendu_sans, rendu_avec = nil, nil
    appels = compter_parsings do
      rendu_sans = chat_rich_body(sans)
      assert_equal 0, appels_courants, "un corps sans lien ne doit JAMAIS atteindre Nokogiri"
      rendu_avec = chat_rich_body(avec)
    end

    assert_equal 1, appels, "un corps à lien parse exactement une fois"
    assert_includes rendu_sans, "sans lien"
    assert_not_includes rendu_sans, "<a"
    assert_includes rendu_avec, "_blank"
  end

  # …et un fil de cinquante lignes ne change pas d'ordre de grandeur. Le nombre
  # de requêtes SQL est la mesure DURE (elle ne dépend pas de la charge de la
  # machine) : le helper travaille sur du HTML déjà rendu, il ne peut pas en
  # ajouter. Les millisecondes sont imprimées pour qu'on les lise, et bornées
  # très largement — une assertion serrée sur le temps mentirait sous trois
  # workers.
  test "un fil de cinquante lignes ne coûte pas plus de requêtes qu'avant" do
    50.times { |i| poser_ligne(%(<div>ligne #{i} — <a href="#{INTERNE_RELATIF}">la tâche</a></div>)) }
    lignes = @campfire.lines.includes(:rich_text_rich_body).to_a

    sans = mesurer { lignes.each { |l| l.rich_body.to_s } }
    avec = mesurer { lignes.each { |l| chat_rich_body(l) } }

    puts "[#1258] 50 lignes riches à lien — rendu nu : #{sans[:sql]} requêtes / #{sans[:ms].round(1)} ms · " \
         "avec chat_rich_body : #{avec[:sql]} requêtes / #{avec[:ms].round(1)} ms"

    assert_equal sans[:sql], avec[:sql], "le helper n'ajoute aucune requête : il travaille sur du HTML déjà rendu"
    assert avec[:ms] < 2000, "50 lignes doivent rester sous la seconde et demie, mesuré : #{avec[:ms].round(1)} ms"
  end

  private

  # Le compteur d'appels au parseur HTML — la sonde de l'ISC-1291. On remplace
  # le point d'entrée le temps du bloc, et on le remet en place quoi qu'il
  # arrive : c'est une classe globale, on ne la laisse pas modifiée derrière soi.
  def compter_parsings
    @appels_parsing = 0
    origine = Nokogiri::HTML4::DocumentFragment.method(:parse)
    compteur = -> { @appels_parsing += 1 }
    Nokogiri::HTML4::DocumentFragment.define_singleton_method(:parse) do |*args, **kwargs|
      compteur.call
      origine.call(*args, **kwargs)
    end
    yield
    @appels_parsing
  ensure
    Nokogiri::HTML4::DocumentFragment.define_singleton_method(:parse, origine)
  end

  def appels_courants = @appels_parsing

  def mesurer
    sql = 0
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") { |*| sql += 1 }
    debut = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    ms = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - debut) * 1000
    { sql: sql, ms: ms }
  ensure
    ActiveSupport::Notifications.unsubscribe(abonnement) if abonnement
  end

  # Ce qui part réellement sur le fil Turbo, sans passer par une requête. Les
  # charges utiles arrivent ENCODÉES (JSON) : les lire brutes ferait chercher
  # `data-testid` dans du `<`, et le test serait vert pour de mauvaises
  # raisons — ou rouge sans rien dire.
  def capturer_diffusions(cible)
    flux = Turbo::StreamsChannel.send(:stream_name_from, cible)
    avant = broadcasts(flux).size
    yield
    broadcasts(flux).drop(avant).map { |charge| JSON.parse(charge) rescue charge }.join
  end
end
