# v2 (C3) : LES DOUBLONS ET LA FUSION de la lentille Contacts, tels que les
# écrans v1 `Contacto::DuplicatesController` et `Contacto::MergesController` les
# montrent et les font, dans le hub courant.
#
# Rien n'est réécrit :
#   · les groupes sont ceux de `ContactDuplicates` (mêmes clés, même fiche
#     proposée, mêmes compteurs de ce que chaque fiche porte) ;
#   · la fusion est `Contact#merge_into!`, dans `Contact.transaction_rejouable`,
#     TOUT OU RIEN : une fiche refusée annule le groupe entier (comme
#     `DuplicatesController#create`) ;
#   · chaque fiche se résout dans `hub.contacts` : une fiche d'un autre hub est
#     introuvable (404), jamais fusionnée.
#
# La fusion d'une paire (écran « Fusionner ») et celle d'un groupe (écran
# « Doublons ») sont le même geste : une fiche gardée, une ou plusieurs
# fiches absorbées.
class ContactsMerge
  PER_PAGE = 60

  class NothingToCheck < StandardError; end

  def initialize(hub:)
    @hub = hub
  end

  def groups = @groups ||= ContactDuplicates.of_the_hub(@hub)

  # GET /my/contacts/duplicates
  def duplicates_json
    {
      total: groups.size,
      groups: groups.map do |g|
        proposed = g.to_keep.contact.id
        {
          key: "groupe-#{g.records.map { |f| f.contact.id }.min}",
          type: g.kind,
          reasons: g.reasons.map { |r| { key: r.to_s, label: I18n.t("contacto_doublons.raisons.#{r}") } },
          proposed_id: proposed,
          records: g.records.map { |f| record_sheet(f.contact, f.links) }
        }
      end
    }
  end

  # GET /my/contacts/merge : sans `contact_id`, le choix de la fiche à
  # fusionner (recherche, 60 premières) ; avec, la comparaison : la fiche qui
  # sera absorbée, les fiches de son groupe de doublons d'abord, puis les
  # autres fiches du même type (recherche, 60 premières).
  def comparison_json(contact_id:, q:)
    q = q.to_s.strip
    duplicate_groups = groups.size
    return choice_json(q).merge(duplicate_groups: duplicate_groups) if contact_id.blank?

    losing = @hub.contacts.find(contact_id)
    group = groups.find { |g| g.records.any? { |f| f.contact.id == losing.id } }
    suggestions = group ? group.records.map(&:contact).reject { |c| c.id == losing.id } : []
    scope = @hub.contacts.outside_demo.where(kind: losing.kind).where.not(id: [ losing.id, *suggestions.map(&:id) ])
    scope = scope.complete_search(q) if q.present?
    total = scope.count
    candidates = scope.sorted_by_poster_name.limit(PER_PAGE).to_a
    links = ContactDuplicates.links_by_contact([ losing.id, *suggestions.map(&:id), *candidates.map(&:id) ])
    {
      duplicate_groups: duplicate_groups, q: q,
      losing: record_sheet(losing, links[losing.id]).merge(
        transfer: {
          registrations: losing.participants_count_for_merge,
          labels: losing.tags.count,
          links: losing.links_count_for_merge
        }
      ),
      suggestions: suggestions.map { |c| record_sheet(c, links[c.id]) },
      candidates: candidates.map { |c| record_sheet(c, links[c.id]) },
      total: total
    }
  end

  # POST /my/contacts/merge : la fiche gardée absorbe les fiches cochées.
  # Rend la fiche gardée relue.
  def merge_records!(keep_id:, absorbed_ids:, actor:)
    kept = @hub.contacts.find(keep_id)
    ids = Array(absorbed_ids).map(&:to_s).grep(/\A\d+\z/).map(&:to_i).uniq - [ kept.id ]
    raise NothingToCheck if ids.empty?

    absorbed = ids.map { |id| @hub.contacts.find(id) } # 404 dès qu'une fiche manque au hub
    names = absorbed.map(&:display_name)
    Contact.replayable_transaction { absorbed.each { |c| kept.reload.merge_into!(c.reload, actor: actor) } }
    [ kept.reload, names ]
  end

  def record_sheet(contact, links)
    links ||= {}
    gates = links.select { |_, n| n.positive? }
    {
      id: contact.id,
      name: contact.display_name,
      initials: initials(contact),
      organisation: contact.organisation?,
      email: contact.email.presence,
      phone: contact.phone.presence,
      vat: contact.vat_number.presence,
      created_on: contact.created_at.to_date.iso8601,
      url: "/contacto/contacts/#{contact.id}",
      gate: gates.map { |key, n| I18n.t("contacto_doublons.liens.#{key}", count: n) },
      weight: links.values.sum
    }
  end

  private

  def choice_json(q)
    scope = @hub.contacts.outside_demo
    scope = scope.complete_search(q) if q.present?
    total = scope.count
    contacts = scope.sorted_by_poster_name.limit(PER_PAGE).to_a
    links = ContactDuplicates.links_by_contact(contacts.map(&:id))
    { q: q, losing: nil, suggestions: [], candidates: contacts.map { |c| record_sheet(c, links[c.id]) }, total: total }
  end

  # `ContactsHelper#contact_initials`.
  def initials(contact)
    parts = contact.display_name.to_s.split(/[\s.@]+/).reject(&:blank?)
    (parts.first(2).map { |p| p[0] }.join.presence || "?").upcase
  end
end
