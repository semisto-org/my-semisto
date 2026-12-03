# v2 (C3) : LES DOUBLONS ET LA FUSION de la lentille Contacts, tels que les
# écrans v1 `Contacto::DoublonsController` et `Contacto::MergesController` les
# montrent et les font, dans le hub courant.
#
# Rien n'est réécrit :
#   · les groupes sont ceux de `ContactDoublons` (mêmes clés, même fiche
#     proposée, mêmes compteurs de ce que chaque fiche porte) ;
#   · la fusion est `Contact#merge_into!`, dans `Contact.transaction_rejouable`,
#     TOUT OU RIEN : une fiche refusée annule le groupe entier (comme
#     `DoublonsController#create`) ;
#   · chaque fiche se résout dans `hub.contacts` : une fiche d'un autre hub est
#     introuvable (404), jamais fusionnée.
#
# La fusion d'une paire (écran « Fusionner ») et celle d'un groupe (écran
# « Doublons ») sont le même geste : une fiche gardée, une ou plusieurs
# fiches absorbées.
class ContactsFusion
  PAR_PAGE = 60

  class RienACocher < StandardError; end

  def initialize(hub:)
    @hub = hub
  end

  def groupes = @groupes ||= ContactDoublons.du_hub(@hub)

  # GET /my/contacts/doublons
  def doublons_json
    {
      total: groupes.size,
      groupes: groupes.map do |g|
        proposee = g.a_garder.contact.id
        {
          cle: "groupe-#{g.fiches.map { |f| f.contact.id }.min}",
          type: g.kind,
          raisons: g.raisons.map { |r| { cle: r.to_s, libelle: I18n.t("contacto_doublons.raisons.#{r}") } },
          proposee_id: proposee,
          fiches: g.fiches.map { |f| fiche(f.contact, f.liens) }
        }
      end
    }
  end

  # GET /my/contacts/fusion : sans `contact_id`, le choix de la fiche à
  # fusionner (recherche, 60 premières) ; avec, la comparaison : la fiche qui
  # sera absorbée, les fiches de son groupe de doublons d'abord, puis les
  # autres fiches du même type (recherche, 60 premières).
  def comparaison_json(contact_id:, q:)
    q = q.to_s.strip
    groupes_doublons = groupes.size
    return choix_json(q).merge(groupes_doublons: groupes_doublons) if contact_id.blank?

    perdant = @hub.contacts.find(contact_id)
    groupe = groupes.find { |g| g.fiches.any? { |f| f.contact.id == perdant.id } }
    suggestions = groupe ? groupe.fiches.map(&:contact).reject { |c| c.id == perdant.id } : []
    scope = @hub.contacts.hors_demo.where(kind: perdant.kind).where.not(id: [ perdant.id, *suggestions.map(&:id) ])
    scope = scope.recherche_complete(q) if q.present?
    total = scope.count
    candidats = scope.tries_par_nom_affiche.limit(PAR_PAGE).to_a
    liens = ContactDoublons.liens_par_contact([ perdant.id, *suggestions.map(&:id), *candidats.map(&:id) ])
    {
      groupes_doublons: groupes_doublons, q: q,
      perdant: fiche(perdant, liens[perdant.id]).merge(
        transfert: {
          inscriptions: perdant.participants_count_for_merge,
          etiquettes: perdant.tags.count,
          liens: perdant.links_count_for_merge
        }
      ),
      suggestions: suggestions.map { |c| fiche(c, liens[c.id]) },
      candidats: candidats.map { |c| fiche(c, liens[c.id]) },
      total: total
    }
  end

  # POST /my/contacts/fusion : la fiche gardée absorbe les fiches cochées.
  # Rend la fiche gardée relue.
  def fusionner!(garder_id:, absorber_ids:, actor:)
    gardee = @hub.contacts.find(garder_id)
    ids = Array(absorber_ids).map(&:to_s).grep(/\A\d+\z/).map(&:to_i).uniq - [ gardee.id ]
    raise RienACocher if ids.empty?

    absorbees = ids.map { |id| @hub.contacts.find(id) } # 404 dès qu'une fiche manque au hub
    noms = absorbees.map(&:display_name)
    Contact.transaction_rejouable { absorbees.each { |c| gardee.reload.merge_into!(c.reload, actor: actor) } }
    [ gardee.reload, noms ]
  end

  def fiche(contact, liens)
    liens ||= {}
    portes = liens.select { |_, n| n.positive? }
    {
      id: contact.id,
      nom: contact.display_name,
      initiales: initiales(contact),
      organisation: contact.organisation?,
      email: contact.email.presence,
      telephone: contact.phone.presence,
      tva: contact.vat_number.presence,
      cree_le: contact.created_at.to_date.iso8601,
      url: "/contacto/contacts/#{contact.id}",
      porte: portes.map { |cle, n| I18n.t("contacto_doublons.liens.#{cle}", count: n) },
      poids: liens.values.sum
    }
  end

  private

  def choix_json(q)
    scope = @hub.contacts.hors_demo
    scope = scope.recherche_complete(q) if q.present?
    total = scope.count
    contacts = scope.tries_par_nom_affiche.limit(PAR_PAGE).to_a
    liens = ContactDoublons.liens_par_contact(contacts.map(&:id))
    { q: q, perdant: nil, suggestions: [], candidats: contacts.map { |c| fiche(c, liens[c.id]) }, total: total }
  end

  # `ContactsHelper#contact_initials`.
  def initiales(contact)
    parts = contact.display_name.to_s.split(/[\s.@]+/).reject(&:blank?)
    (parts.first(2).map { |p| p[0] }.join.presence || "?").upcase
  end
end
