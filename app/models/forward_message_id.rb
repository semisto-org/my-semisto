# #818 — un Message-ID appartenant au fil d'un transfert d'e-mail.
#
# La table accumule TOUS les identifiants d'un fil : celui du transfert d'origine,
# puis un par réponse que nous émettons. Une personne répond au message qu'elle a
# sous les yeux, pas forcément au premier — il faut donc pouvoir retrouver le fil
# depuis n'importe lequel de ses identifiants.
class ForwardMessageId < ApplicationRecord
  belongs_to :recording

  validates :message_id, presence: true, uniqueness: true

  # Les crochets de RFC 5322 (`<abc@host>`) ne font pas partie de l'identifiant :
  # `Mail` les rend tantôt avec, tantôt sans selon l'en-tête lu. On range toujours
  # la forme NUE, sinon la même valeur s'écrit de deux façons et ne se retrouve
  # plus.
  def self.normalize(raw) = raw.to_s.strip.delete_prefix("<").delete_suffix(">").presence

  def self.remember(recording, raw)
    id = normalize(raw)
    return nil if id.blank?

    find_or_create_by!(message_id: id) { |m| m.recording = recording }
  end

  # Le recording de fil désigné par l'un de ces identifiants, s'il en est un.
  def self.thread_for(raws)
    ids = Array(raws).filter_map { |raw| normalize(raw) }
    return nil if ids.empty?

    where(message_id: ids).includes(:recording).first&.recording
  end
end
