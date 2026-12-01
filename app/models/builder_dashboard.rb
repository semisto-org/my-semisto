# ISC-1164 (#1184) — LE TABLEAU DE BORD DES BÂTISSEURS.
#
# Des CHIFFRES NUS, sans bibliothèque de graphiques. Ce que ce tableau doit
# répondre tient en quatre questions, et aucune n'a besoin d'une courbe :
# combien de demandes attendent, est-ce que ça arrive plus vite qu'avant, où ça
# coince (quels écrans, quels sujets), et combien de gens attendent encore une
# première réponse.
#
# Un OBJET RUBY PUR, pas un contrôleur qui calcule : les médianes se testent sur
# des fixtures datées, sans passer par une requête HTTP, et la même classe
# servira le jour où ces chiffres partiront dans un digest.
#
# LES MÉDIANES SE CALCULENT EN RUBY. Un `percentile_cont` PostgreSQL aurait été
# plus court et aurait rendu le calcul illisible pour qui relit ce fichier ; les
# volumes se comptent en centaines de demandes, pas en millions, et une médiane
# sur quelques centaines de valeurs ne coûte rien à trier.
class BuilderDashboard
  # 90 jours : assez pour que les médianes ne sautent pas au premier retard,
  # assez court pour qu'elles parlent de MAINTENANT. Une médiane sur toute
  # l'histoire d'un produit dirait surtout comment on travaillait l'an dernier.
  FENETRE = 90.days
  TOP = 5

  attr_reader :scope

  # `scope` est une relation de `Recording` déjà filtrée par la visibilité
  # (`Recording.visible_to`, exception builder comprise) : ce tableau RÉTRÉCIT ce
  # qu'on lui donne, il n'ouvre rien.
  def initialize(scope:, now: Time.current)
    @scope = scope
    @now = now
  end

  # Les sept pastilles, dans l'ordre du graphe — jamais dans l'ordre alphabétique
  # d'un `group`, qui ferait sauter « Livré » entre « À l'étude » et « En cours ».
  def counts_by_status
    comptes = demandes.group("builder_requests.status").count
    BuilderRequest::STATUSES.index_with { |statut| comptes.fetch(statut, 0) }
  end

  def total = demandes.count

  def new_last_7_days  = demandes.where("recordings.created_at >= ?", @now - 7.days).count
  def new_last_30_days = demandes.where("recordings.created_at >= ?", @now - 30.days).count

  # Création → PREMIER commentaire d'un porteur du grant ou de Nova. Un
  # commentaire entre membres ne compte pas : la question qu'on se pose ici est
  # « combien de temps quelqu'un de l'équipe met-il à répondre ».
  def median_first_response = mediane(delais_de_premiere_reponse)

  # Création → `delivered_at`. Les demandes rouvertes gardent leur `delivered_at` :
  # le délai mesuré est bien celui de la première livraison, ce qui est la
  # question posée.
  def median_delivery = mediane(delais_de_livraison)

  # Les écrans d'où partent le plus de demandes — c'est la carte des endroits qui
  # coincent, et elle se lit sans rien savoir du code.
  def top_screens
    recents.where.not(builder_requests: { screen: nil })
           .group("builder_requests.screen").count
           .sort_by { |nom, nombre| [ -nombre, nom ] }.first(TOP)
  end

  def top_tags
    recents.joins(<<~SQL.squish)
      INNER JOIN builder_request_tags ON builder_request_tags.builder_request_id = builder_requests.id
      INNER JOIN tags ON tags.id = builder_request_tags.tag_id
    SQL
           .group("tags.name").count
           .sort_by { |nom, nombre| [ -nombre, nom ] }.first(TOP)
  end

  # « Sans réponse », au sens EXACT du filtre de la lentille (B3) : c'est le même
  # objet qui compte, donc le chiffre et le lien ne peuvent pas diverger.
  def unanswered
    # `with_indifferent_access` et pas un hash nu : `BuilderRequestQuery` lit ses
    # paramètres tantôt par symbole (`params[:kind]`), tantôt par chaîne (la
    # boucle sur `FLAGS`), parce qu'il est écrit pour des `ActionController::
    # Parameters`. Un hash nu lui aurait rendu `nil` sur la moitié des accès —
    # et le chiffre serait sorti faux sans lever.
    BuilderRequestQuery.new(scope: scope, params: { unanswered: "1" }.with_indifferent_access,
                            builder: true).count
  end

  # ── ISC-1181 (#1186) — LA FABRICATION, EN TROIS CHIFFRES ────────────────────
  #
  # La question à laquelle ils répondent est « la boucle tourne-t-elle ? ».
  # Trois chiffres suffisent, et il fallait les trois : combien de demandes ont
  # atteint GitHub, combien y sont en travail, combien en sont ressorties ce
  # mois-ci. Le premier seul ne dirait pas si ça avance ; le dernier seul ne
  # dirait pas s'il y a de quoi avancer.
  def with_issue = demandes.where.not(builder_requests: { github_issue_number: nil }).count

  def in_fabrication = demandes.where(builder_requests: { status: "in_progress" }).count

  # Le MOIS CALENDAIRE, pas trente jours glissants : c'est le chiffre qu'on cite
  # en réunion (« ce mois-ci, on a livré sept demandes »), et une fenêtre
  # glissante en aurait donné un autre chaque jour.
  def delivered_this_month
    demandes.where("builder_requests.delivered_at >= ?", @now.beginning_of_month).count
  end

  private

  def demandes
    scope.joins("INNER JOIN builder_requests ON builder_requests.id = recordings.recordable_id")
  end

  def recents = demandes.where("recordings.created_at >= ?", @now - FENETRE)

  # Une requête, pas une par demande : les identifiants des porteurs du grant
  # (Nova comprise, elle l'a) puis le premier commentaire de chacun d'eux.
  def delais_de_premiere_reponse
    ids = recents.pluck("recordings.id", "recordings.created_at").to_h
    return [] if ids.empty?

    premiers = Recording.where(parent_id: ids.keys, recordable_type: "Comment", status: "active")
                        .where(creator_id: repondants)
                        .group(:parent_id).minimum(:created_at)
    premiers.filter_map { |id, quand| quand - ids[id] if ids[id] }
  end

  def repondants
    InterfaceGrant.where(interface: "builder", hub_id: nil).select(:user_id)
  end

  def delais_de_livraison
    recents.where.not(builder_requests: { delivered_at: nil })
           .pluck("builder_requests.delivered_at", "recordings.created_at")
           .map { |livre, cree| livre - cree }
  end

  # La médiane, écrite en toutes lettres : moyenne des deux valeurs centrales sur
  # un effectif pair. `nil` sur un échantillon vide — l'écran affiche alors « — »
  # plutôt qu'un zéro qui voudrait dire « instantané ».
  def mediane(valeurs)
    return nil if valeurs.empty?

    triees = valeurs.sort
    milieu = triees.size / 2
    triees.size.odd? ? triees[milieu] : (triees[milieu - 1] + triees[milieu]) / 2.0
  end
end
