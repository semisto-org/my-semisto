# 2026-10-21 — DEUX FICHES MEMBRE POUR UNE SEULE PERSONNE, dont l'une n'a pas de
# compte. Cas typique (relevé du jour) : un designer a son compte sous
# @semisto.org, et la reprise de l'ancienne app lui a laissé un second Member
# sous sa Gmail — avec parfois son adhésion, ses inscriptions, ses palettes.
#
# La fusion de comptes (#549, `UserMerge`) exige deux Users ; ici l'absorbé n'en
# a pas. On réutilise exactement sa mécanique membre (`UserMerge#merge_members!`
# et son registre `MEMBER_MOVES`, tenu complet par sa probe) — une seule adhésion
# par hub, contacts, portefeuille Semos, panier — puis l'adresse de l'absorbé
# devient une adresse SECONDAIRE confirmée du survivant : elle ouvre la porte,
# et les notifications restent sur la principale du survivant.
#
# Définitif, comme la fusion de comptes. Deux comptes ? → `UserMerge`.
class MemberMerge
  class Error < StandardError; end

  attr_reader :survivor, :absorbed, :actor

  def initialize(survivor:, absorbed:, actor: nil)
    @survivor = survivor
    @absorbed = absorbed
    @actor = actor
  end

  # Ce que la fusion déplacerait — rien n'est touché.
  def preview
    {
      survivor: { id: survivor.id, name: survivor.name, email: survivor.email, account: survivor.user.present? },
      absorbed: { id: absorbed.id, name: absorbed.name, email: absorbed.email, account: absorbed.user.present? },
      enrollments: MemberEnrollment.where(member_id: absorbed.id).count,
      contacts: Contact.where(member_id: absorbed.id).count,
      semos_accounts: SemosAccount.where(member_id: absorbed.id).count,
      secondary_emails: absorbed.secondary_emails.count
    }
  end

  def perform!
    validate!
    absorbed_email = absorbed.email

    Member.transaction do
      merger = UserMerge.new(survivor: survivor.user, absorbed: nil, actor: actor)
      merger.merge_members!(absorbed, survivor)
      absorbed.reload.destroy!
      # Ses propres secondaires ont suivi par le registre ; son adresse principale
      # les rejoint, confirmée — elle était la sienne.
      survivor.secondary_emails.create!(email: absorbed_email, confirmed_at: Time.current)
    end
    survivor.reload
  end

  private

  def validate!
    raise Error, "les deux fiches doivent exister" unless survivor&.persisted? && absorbed&.persisted?
    raise Error, "on ne fusionne pas une fiche avec elle-même" if survivor.id == absorbed.id
    raise Error, "#{absorbed.email} a un compte : utiliser la fusion de comptes (UserMerge)" if absorbed.user
  end
end
