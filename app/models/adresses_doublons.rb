# 2026-10-21 — LES PERSONNES EN DOUBLE, À RELIRE AVANT DE FUSIONNER.
#
# Lecture seule. Regroupe les fiches Member qui portent le même nom (casse,
# accents et ordre « NOM Prénom » / « Prénom Nom » ignorés) sous des adresses
# différentes, et propose une fiche à garder : celle qui a un compte, à défaut
# celle en @semisto.org, à défaut la plus ancienne. Un même nom n'est PAS une
# preuve — deux homonymes, un couple qui partage une boîte : c'est une liste à
# relire, et chaque fusion se lance une à une (`adresses:fusionner`).
class AdressesDoublons
  Groupe = Data.define(:cle, :garder, :absorber)

  def self.cle_de_nom(nom)
    I18n.transliterate(nom.to_s).downcase.scan(/[a-z]+/).sort.join(" ").presence
  end

  def self.groupes
    members = Member.where.not(email: [ nil, "" ]).where.not("email LIKE ?", "%.invalid")
                    .includes(:user, member_enrollments: :hub).to_a
    members.group_by { cle_de_nom(_1.name) }
           .reject { |cle, liste| cle.nil? || liste.size < 2 }
           .sort_by(&:first)
           .map do |cle, liste|
             garder = liste.min_by { |m| [ m.user ? 0 : 1, m.email.end_with?("@semisto.org") ? 0 : 1, m.created_at ] }
             Groupe.new(cle: cle, garder: garder, absorber: liste - [ garder ])
           end
  end

  def self.ligne(member)
    compte = member.user ? "compte" : "sans compte"
    hubs = member.member_enrollments.map { _1.hub.name }.uniq
    adhesion = hubs.any? ? "adhésion #{hubs.join(', ')}" : "pas d'adhésion"
    "##{member.id} #{member.email} — #{member.name} — #{compte}, #{adhesion}"
  end

  def self.to_text(groupes)
    return "Aucun doublon probable." if groupes.empty?

    groupes.map { |g|
      [ "• #{g.garder.name}",
        "    garder   : #{ligne(g.garder)}",
        *g.absorber.map { "    absorber : #{ligne(_1)}" } ].join("\n")
    }.join("\n") + "\n\n#{groupes.size} groupe(s)."
  end
end
