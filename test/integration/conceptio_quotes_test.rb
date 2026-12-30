require "test_helper"

# 7b.4-V1.x T3 (ISC-520→522, D7) — le module devis. Ce que ce banc prouve et
# qui ne se voit pas à l'œil : les totaux sont CALCULÉS des lignes (jamais
# saisis), un devis importé sans lignes garde ses montants d'origine et le DIT,
# une nouvelle version ne touche pas l'ancienne, et accepter deux fois ne fait
# qu'UNE recette dans Administratio.
class ConceptioQuotesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Martin", kind: "design", creator: @user, access: "all_access")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def create_quote(lines: [ { description: "Fourniture de plants", quantity: "10", unit: "plant", unit_price: "12,50" } ], vat_rate: "21")
    post project_quotes_path(@design),
         params: { title: "Verger Martin", vat_rate: vat_rate, lines: lines.each_with_index.to_h { |l, i| [ i.to_s, l ] } }
    @design.recordings.active.where(recordable_type: "Quote").order(:id).last
  end

  test "un devis se crée avec ses lignes, et ses totaux se calculent" do
    recording = create_quote
    quote = recording.recordable

    assert_equal "Verger Martin", quote.title
    assert_equal 1, quote.version
    assert_equal "draft", quote.status
    assert_equal 1, quote.lines.size
    # 10 × 12,50 € = 125,00 € HT ; TVA 21 % = 26,25 € ; TTC = 151,25 €
    assert_equal 12_500, quote.subtotal_cents
    assert_equal 2_625, quote.vat_cents
    assert_equal 15_125, quote.total_cents
    assert_not quote.from_legacy_amounts?

    get project_quote_path(@design, recording)
    assert_response :success
    assert_select "[data-testid=quote-subtotal]", text: /125,00/
    # Les nombres se rendent en français : « 10 », pas « 10.0 » ; « 12,50 », pas « 12.5 ».
    assert_select "[data-testid^=quote-line-] input[name=quantity][value=?]", "10"
    assert_select "[data-testid^=quote-line-] input[name=unit_price][value=?]", "12,50"
    assert_select "[data-testid=quote-total]", text: /151,25/
  end

  test "une ligne éditée recalcule les totaux, une ligne retirée aussi" do
    recording = create_quote
    line_recording = recording.children.active.where(recordable_type: "QuoteLine").first

    patch project_quote_line_path(@design, recording, line_recording),
          params: { quantity: "20" }, as: :json
    assert_response :success
    assert_includes response.parsed_body["subtotal"], "250,00"
    assert_equal 25_000, recording.recordable.subtotal_cents

    delete project_quote_line_path(@design, recording, line_recording)
    assert_equal 0, recording.recordable.subtotal_cents
    assert_equal "trashed", line_recording.reload.status
  end

  test "un taux exonéré ne facture aucune TVA" do
    recording = create_quote(vat_rate: "exempt")
    assert_equal 12_500, recording.recordable.subtotal_cents
    assert_equal 0, recording.recordable.vat_cents
    assert_equal 12_500, recording.recordable.total_cents
  end

  test "le devis proposé depuis la palette reprend les specimens chiffrés, sans rien écrire" do
    palette = @design.install_tool!(kind: "palette", creator: @user).root_recording
    Recording.compose!(bucket: @design, creator: @user, parent: palette, title: "Pommier",
                       recordable: PaletteItem.new(name: "Malus domestica", common_name: "Pommier", strata: "canopy",
                                                   quantity: 4, unit_price_cents: 3_500, status: "validated"))
    Recording.compose!(bucket: @design, creator: @user, parent: palette, title: "Cassissier",
                       recordable: PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier", strata: "shrub",
                                                   quantity: 12, unit_price_cents: 800, status: "proposed"))
    # Un specimen ÉCARTÉ n'est pas chiffré : on ne facture pas ce qu'on a renoncé à planter.
    Recording.compose!(bucket: @design, creator: @user, parent: palette, title: "Kiwi",
                       recordable: PaletteItem.new(name: "Actinidia", common_name: "Kiwi", strata: "vine",
                                                   quantity: 2, unit_price_cents: 1_500, status: "discarded"))

    assert_no_difference -> { Quote.count } do
      get new_project_quote_path(@design, from: "palette")
    end
    assert_response :success
    assert_select "[data-testid=proposed-intro]"
    # La désignation dit CE QU'ON LIVRE : nom d'usage, nom botanique, et le
    # conditionnement quand il est connu (ISC-563).
    assert_select "[data-testid=proposed-lines] input[value=?]", "Pommier (Malus domestica)"
    # Le prix de la palette arrive FORMATÉ en français, prêt à être révisé.
    assert_select "[data-testid=proposed-lines] input[value=?]", "35,00"
    assert_select "[data-testid=proposed-lines] input[value=?]", "Cassissier (Ribes nigrum)"
    assert_select "[data-testid=proposed-lines] input[value^=?]", "Kiwi", 0,
      "un specimen écarté ne se chiffre pas"
  end

  # « 200 plant » sur un document qui part chez un client, et une désignation qui
  # ne dit pas si l'on vend un racine nue 150/175 ou un conteneur de 15 L.
  test "la ligne proposée dit ce qu'on livre, et son unité s'accorde" do
    palette = @design.install_tool!(kind: "palette", creator: @user).root_recording
    Recording.compose!(bucket: @design, creator: @user, parent: palette, title: "Châtaignier",
                       recordable: PaletteItem.new(name: "Castanea sativa", common_name: "Châtaignier",
                                                   strata: "canopy", quantity: 1, unit_price_cents: 1_410,
                                                   conditioning: "Racines nues 150/175", status: "validated"))
    Recording.compose!(bucket: @design, creator: @user, parent: palette, title: "Ail des ours",
                       recordable: PaletteItem.new(name: "Allium ursinum", common_name: "Ail des ours",
                                                   strata: "ground_cover", quantity: 200, unit_price_cents: 90,
                                                   status: "validated"))

    get new_project_quote_path(@design, from: "palette")
    assert_select "[data-testid=proposed-lines] input[value=?]",
                  "Châtaignier (Castanea sativa), Racines nues 150/175"
    # Sans conditionnement connu, on n'invente pas de calibre : on le tait.
    assert_select "[data-testid=proposed-lines] input[value=?]", "Ail des ours (Allium ursinum)"
    assert_select "[data-testid=proposed-lines] input[value=?]", "plant", 1
    assert_select "[data-testid=proposed-lines] input[value=?]", "plants", 1
  end

  test "le devis proposé chiffre la quantité COMPOSÉE, pas celle de la palette" do
    # Le défaut trouvé en passe designer : le devis reprenait
    # `palette_items.quantity` — le repère que le designer note en retenant une
    # espèce — alors que le plan compose une tout autre quantité. Sur le jardin de
    # démonstration, 300 cassissiers composés arrivaient au devis en 12.
    palette = @design.install_tool!(kind: "palette", creator: @user).root_recording
    item = Recording.compose!(bucket: @design, creator: @user, parent: palette, title: "Cassissier",
                              recordable: PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier", strata: "shrub",
                                                          quantity: 12, unit_price_cents: 800, status: "validated"))
    # Un specimen retenu mais posé nulle part garde la quantité de la palette :
    # c'est la seule qu'on ait.
    Recording.compose!(bucket: @design, creator: @user, parent: palette, title: "Ail des ours",
                       recordable: PaletteItem.new(name: "Allium ursinum", common_name: "Ail des ours", strata: "herbaceous",
                                                   quantity: 25, unit_price_cents: 400, status: "validated"))

    concept = @design.install_tool!(kind: "plan", creator: @user).root_recording
    patch = Recording.compose!(bucket: @design, creator: @user, parent: concept, title: "Verger",
                               recordable: Patch.new(name: "Verger", vertices: [ [ 0.1, 0.1 ], [ 0.5, 0.1 ], [ 0.5, 0.5 ] ]))
    # Deux patches composent le même specimen : la quantité maître est leur SOMME.
    Recording.compose!(bucket: @design, creator: @user, parent: patch, title: nil,
                       recordable: PatchItem.new(palette_item: item.recordable, quantity: 180))
    other = Recording.compose!(bucket: @design, creator: @user, parent: concept, title: "Lisière",
                               recordable: Patch.new(name: "Lisière", vertices: [ [ 0.6, 0.6 ], [ 0.9, 0.6 ], [ 0.9, 0.9 ] ]))
    Recording.compose!(bucket: @design, creator: @user, parent: other, title: nil,
                       recordable: PatchItem.new(palette_item: item.recordable, quantity: 120))

    get new_project_quote_path(@design, from: "palette")
    assert_response :success
    # `assert_select` avec `?` consomme l'argument suivant comme VALEUR de
    # substitution et le dernier comme test d'égalité du texte : un message passé
    # là devient l'attendu, et l'échec parle d'une chaîne qu'on n'a jamais visée.
    # On écrit donc le sélecteur en entier et on passe le comparateur en Hash.
    assert_select "[data-testid=proposed-lines] input[value='300']", { count: 1 },
      "la quantité proposée doit être la somme composée (180 + 120), pas les 12 de la palette"
    assert_select "[data-testid=proposed-lines] input[value='12']", { count: 0 },
      "la quantité de palette ne doit plus servir dès qu'un patch compose le specimen"
    assert_select "[data-testid=proposed-lines] input[value='25']", { count: 1 },
      "un specimen jamais composé garde la quantité de la palette en repli"
  end

  test "un devis sorti du brouillon ne se réécrit plus, ni à l'écran ni par HTTP" do
    recording = create_quote
    line_recording = recording.children.active.where(recordable_type: "QuoteLine").first
    patch project_quote_path(@design, recording), params: { transition: "accept" }

    get project_quote_path(@design, recording)
    assert_response :success
    assert_select "[data-testid=quote-locked]", 1, "l'écran doit dire pourquoi le devis est figé"
    assert_select "[data-testid=add-line]", 0
    assert_select "[data-testid=delete-line-#{line_recording.id}]", 0
    assert_select "[data-testid^=quote-line-] input[name=unit_price]", 0,
      "les lignes d'un devis figé se lisent, elles ne s'éditent pas"

    # La garde vit sur le MODÈLE : la route directe la rencontre aussi.
    assert_no_changes -> { line_recording.recordable.reload.unit_price_cents } do
      patch project_quote_line_path(@design, recording, line_recording), params: { unit_price: "999" }
      assert_response :unprocessable_entity
    end
    assert_no_difference -> { recording.children.active.where(recordable_type: "QuoteLine").count } do
      post project_quote_lines_path(@design, recording), params: { description: "Ajout indu", quantity: "1" }
      delete project_quote_line_path(@design, recording, line_recording)
    end
    # Le titre et le taux non plus — la route existe sans que l'écran l'expose.
    assert_no_changes -> { recording.reload.title } do
      patch project_quote_path(@design, recording), params: { title: "Renommé après coup" }
    end
  end

  test "une palette sans prix le dit plutôt que de laisser croire au chiffrage" do
    palette = @design.install_tool!(kind: "palette", creator: @user).root_recording
    Recording.compose!(bucket: @design, creator: @user, parent: palette, title: "Consoude",
                       recordable: PaletteItem.new(name: "Symphytum", common_name: "Consoude", strata: "herbaceous",
                                                   quantity: 30, unit_price_cents: 0, status: "validated"))

    get new_project_quote_path(@design, from: "palette")
    assert_select "[data-testid=proposed-unpriced]"
  end

  test "une nouvelle version recopie les lignes et laisse l'ancienne intacte" do
    recording = create_quote
    patch project_quote_path(@design, recording), params: { transition: "send" }
    assert_equal "sent", recording.recordable.reload.status

    post new_version_project_quote_path(@design, recording)
    versions = @design.recordings.active.where(recordable_type: "Quote").preload(:recordable).map(&:recordable)
    assert_equal 2, versions.size
    v2 = versions.max_by(&:version)
    assert_equal [ 2, "draft" ], [ v2.version, v2.status ]
    assert_equal 12_500, v2.subtotal_cents, "les lignes suivent la nouvelle version"
    assert_equal "sent", recording.recordable.reload.status, "un devis envoyé ne se réécrit pas"
  end

  # Le bouton ne s'offrait qu'au brouillon : un courriel qui rebondit, une
  # adresse fautive ou un porteur ajouté après coup et le devis ne pouvait plus
  # jamais partir.
  test "un devis envoyé peut repartir — l'envoi n'est pas un geste à un coup" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Claire", last_name: "Desmet",
                                    email: "claire@example.org")
    ProjectHolder.create!(project: @design, contact: contact, primary: true)
    recording = create_quote
    patch project_quote_path(@design, recording), params: { transition: "send" }
    first_sending = recording.recordable.reload.sent_on

    get project_quote_path(@design, recording)
    assert_select "[data-testid=send-quote]", 1, "un devis envoyé doit pouvoir repartir"
    assert_select "[data-testid=send-quote]", text: /Renvoyer/

    travel 2.days do
      assert_enqueued_emails 1 do
        patch project_quote_path(@design, recording), params: { transition: "send" }
      end
      assert_equal first_sending, recording.recordable.reload.sent_on,
                   "la date du PREMIER envoi fait courir la validité"
    end
  end

  # « Jardin-forêt — Jardin-forêt du Coteau — Yvoir » : sept designs sur sept
  # commencent par « Jardin-forêt » dans ce hub, c'est la convention de nommage.
  # Le titre part chez le client, sur sa page et dans son courriel.
  test "le titre par défaut d'un devis ne bégaie pas" do
    assert_equal "Jardin-forêt du Coteau — Yvoir", Quote.default_title("Jardin-forêt du Coteau — Yvoir")
    assert_equal "Jardin forêt Dupont", Quote.default_title("Jardin forêt Dupont"),
                 "la comparaison ignore accents et ponctuation"
    assert_equal "jardin-foret démo", Quote.default_title("jardin-foret démo")
    # Et le préfixe reste quand le nom ne le dit pas.
    assert_equal "Jardin-forêt : Clos des Sureaux", Quote.default_title("Clos des Sureaux")

    @design.update!(name: "Jardin-forêt Petitjean")
    get new_project_quote_path(@design)
    assert_select "input[name=title][value=?]", "Jardin-forêt Petitjean"
  end

  # Un devis sans IBAN part quand même — le designer décide. Un devis sans
  # AUCUNE ligne, non : le porteur recevrait 0,00 € et un bouton pour accepter,
  # qui déposerait une recette à zéro dans Administratio.
  test "envoyer un devis vide demande confirmation, un devis chiffré non" do
    empty = Recording.compose!(bucket: @design, creator: @user, title: "Devis vide",
                              recordable: Quote.new(version: 9, status: "draft", vat_rate: "21"))
    get project_quote_path(@design, empty)
    assert_select "[data-testid=send-quote][data-turbo-confirm*='0,00 €']", 1

    get project_quote_path(@design, create_quote)
    assert_select "[data-testid=send-quote]", 1
    assert_select "[data-testid=send-quote][data-turbo-confirm]", 0
  end

  # …mais on ne redemande pas une signature déjà donnée : `send!` faisait
  # redescendre le statut à « Envoyé » en gardant la date d'acceptation, le nom
  # du signataire et la recette — l'écran disait les deux à la fois.
  test "un devis accepté ne se renvoie pas, ni à l'écran ni par HTTP" do
    recording = create_quote
    patch project_quote_path(@design, recording), params: { transition: "accept" }
    quote = recording.recordable.reload

    get project_quote_path(@design, recording)
    assert_select "[data-testid=send-quote]", 0

    assert_no_enqueued_emails do
      assert_no_changes -> { recording.recordable.reload.status } do
        patch project_quote_path(@design, recording), params: { transition: "send" }
      end
    end
    assert_equal "accepted", quote.reload.status
    assert_raises(ActiveRecord::RecordInvalid) { quote.send! }

    # La liste dit la même chose que la fiche.
    get project_quotes_path(@design)
    assert_select "[data-testid=quote-#{recording.id}]", text: /Accepté le/
  end

  test "accepter dépose UNE recette dans Administratio, jamais deux" do
    recording = create_quote

    assert_difference -> { Revenue.count }, 1 do
      patch project_quote_path(@design, recording), params: { transition: "accept" }
    end
    quote = recording.recordable.reload
    assert_equal "accepted", quote.status
    assert_equal Date.current, quote.accepted_on

    revenue = Revenue.find(quote.revenue_id)
    assert_equal [ @design.id, "Verger Martin", 12_500, "draft" ],
                 [ revenue.project_id, revenue.name, revenue.amount_excl_vat_cents, revenue.status ]
    assert_equal 15_125, revenue.total_incl_vat_cents, "la TVA du devis suit la pièce"

    # Re-accepter : idempotent.
    assert_no_difference -> { Revenue.count } do
      patch project_quote_path(@design, recording), params: { transition: "accept" }
    end

    get project_quote_path(@design, recording)
    assert_select "[data-testid=quote-billed]"
  end

  test "un devis d'un autre hub reste invisible" do
    other_hub = hubs(:catalunya)
    other_user = users(:two)
    Membership.find_or_create_by!(user: other_user, hub: other_hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: other_user, hub: other_hub, interface: "conceptio")
    recording = create_quote

    sign_in_as other_user
    post switch_hub_path(other_hub)
    get project_quote_path(@design, recording)
    assert_response :not_found
  end
end
