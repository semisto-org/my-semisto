# 2026-10-21 — LES PERSONNES EN DOUBLE, À RELIRE AVANT DE FUSIONNER.
#
# Lecture seule. Regroupe les fiches Member qui portent le même nom (casse,
# accents et ordre « NOM Prénom » / « Prénom Nom » ignorés) sous des adresses
# différentes, et propose une fiche à garder : celle qui a un compte, à défaut
# celle en @semisto.org, à défaut la plus ancienne. Un même nom n'est PAS une
# preuve — deux homonymes, un couple qui partage une boîte : c'est une liste à
# relire, et chaque fusion se lance une à une (`addresses:fusionner`).
class DuplicateAddresses
  GroupItem = Data.define(:key, :keep, :absorb)

  def self.name_key(name)
    I18n.transliterate(name.to_s).downcase.scan(/[a-z]+/).sort.join(" ").presence
  end

  def self.groups
    members = Member.where.not(email: [ nil, "" ]).where.not("email LIKE ?", "%.invalid")
                    .includes(:user, member_enrollments: :hub).to_a
    members.group_by { name_key(_1.name) }
           .reject { |key, list| key.nil? || list.size < 2 }
           .sort_by(&:first)
           .map do |key, list|
             keep = list.min_by { |m| [ m.user ? 0 : 1, m.email.end_with?("@semisto.org") ? 0 : 1, m.created_at ] }
             GroupItem.new(key: key, keep: keep, absorb: list - [ keep ])
           end
  end

  def self.row(member)
    account = member.user ? "compte" : "sans compte"
    hubs = member.member_enrollments.map { _1.hub.name }.uniq
    membership = hubs.any? ? "adhésion #{hubs.join(', ')}" : "pas d'adhésion"
    "##{member.id} #{member.email} — #{member.name} — #{account}, #{membership}"
  end

  def self.to_text(groups)
    return "Aucun doublon probable." if groups.empty?

    groups.map { |g|
      [ "• #{g.keep.name}",
        "    garder   : #{row(g.keep)}",
        *g.absorb.map { "    absorber : #{row(_1)}" } ].join("\n")
    }.join("\n") + "\n\n#{groups.size} groupe(s)."
  end
end
