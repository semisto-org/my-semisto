# Administratif (audit comptable, priorité 7) — LECTURE D'UN EXTRAIT CODA, le
# format bancaire belge (Febelfin, version 2) que Triodos, Belfius ou KBC
# exportent : des lignes de 128 caractères, chacune typée par son premier
# chiffre.
#
#   0     en-tête : date de création, BIC de la banque
#   1     ancien solde : compte, signe, montant, date
#   21    mouvement (« article 1 ») : signe, montant, dates, code, communication
#   22    suite du mouvement : communication, référence client, BIC de la contrepartie
#   23    suite : compte et nom de la contrepartie, fin de la communication
#   31-33 informations complémentaires (ignorées : rien de comptable)
#   8     nouveau solde ; 9 fin de fichier
#
# Les montants ont trois décimales ; le signe est un chiffre (0 crédit, 1 débit).
# Un mouvement globalisé (lot de virements) a des lignes de détail (numéro de
# détail ≠ 0000) : seule la ligne globale (détail 0000) est un mouvement, sinon
# on compterait deux fois. Un fichier peut porter plusieurs extraits.
#
# Rien n'est écrit ici : `CodaImport` en fait des mouvements du grand livre.
class CodaStatement
  class Invalid < StandardError; end

  Movement = Struct.new(:sequence, :entry_date, :value_date, :amount_cents, :counterparty_name, :counterparty_account,
                        :communication, :structured, :transaction_code, :bank_ref, keyword_init: true) do
    def credit? = amount_cents.positive?

    # La communication telle qu'on la lit : structurée « +++123/4567/89012+++ »,
    # sinon le texte libre, espaces resserrés.
    def memo
      if structured && communication.start_with?("101") && communication[3, 12].to_s.match?(/\A\d{12}\z/)
        digits = communication[3, 12]
        "+++#{digits[0, 3]}/#{digits[3, 4]}/#{digits[7, 5]}+++"
      else
        communication.squish
      end
    end

    # L'empreinte d'un mouvement : ce qui le distingue d'un autre dans tous les
    # exports qui le contiennent (Triodos ne remplit pas la référence banque).
    def fingerprint
      Digest::SHA256.hexdigest([ entry_date.iso8601, value_date&.iso8601, amount_cents, counterparty_account.to_s,
                                 counterparty_name.to_s.squish.downcase, communication.squish.downcase ].join("|"))[0, 32]
    end
  end

  attr_reader :account, :currency, :created_on, :bic, :old_balance_cents, :old_balance_on,
              :new_balance_cents, :new_balance_on, :movements

  def self.parse(text) = new(text)

  def initialize(text)
    @movements = []
    lines = text.to_s.encode("UTF-8", invalid: :replace, undef: :replace).delete_prefix("﻿").split(/\r?\n/).reject(&:blank?)
    raise Invalid, "vide" if lines.empty?
    raise Invalid, "en-tête absent" unless lines.first.start_with?("0")
    lines.each { |line| read(line.ljust(128)) }
    raise Invalid, "solde absent" if @account.nil? || @new_balance_cents.nil?
  end

  # Le compte, chiffres seuls (« 112233445529 » ou « BE26112233445529 »).
  def account_digits = account.to_s.gsub(/[^0-9A-Z]/, "")

  # L'IBAN du compte : un numéro belge à 12 chiffres reçoit son « BE » et sa clé.
  def iban
    return account_digits if account_digits.match?(/\A[A-Z]{2}\d{2}/)
    return nil unless account_digits.match?(/\A\d{12}\z/)
    check = 98 - ("#{account_digits}111400".to_i % 97)
    format("BE%02d%s", check, account_digits)
  end

  def credits_cents = movements.select(&:credit?).sum(&:amount_cents)
  def debits_cents = movements.reject(&:credit?).sum(&:amount_cents)

  # Le contrôle de l'extrait : ancien solde + mouvements = nouveau solde.
  def balanced? = old_balance_cents.nil? || old_balance_cents + movements.sum(&:amount_cents) == new_balance_cents

  private

  def read(line)
    case line[0]
    when "0"
      @created_on ||= date(line[5, 6])
      @bic ||= line[60, 11].strip.presence
    when "1"
      read_account(line)
      if @old_balance_cents.nil?
        @old_balance_cents = signed(line[42], line[43, 15])
        @old_balance_on = date(line[58, 6])
      end
    when "2"
      read_movement(line)
    when "8"
      @new_balance_cents = signed(line[41], line[42, 15])
      @new_balance_on = date(line[57, 6])
    end
  end

  def read_account(line)
    structure = line[1]
    @account ||= case structure
    when "0" then line[5, 12]
    when "1" then line[5, 34].strip
    when "2" then line[5, 16]
    else line[5, 34].strip
    end
    @currency ||= case structure
    when "0" then line[18, 3]
    when "2" then line[39, 3]
    else line[39, 3]
    end
  end

  def read_movement(line)
    case line[1]
    when "1"
      @current = nil
      return unless line[6, 4] == "0000" # une ligne de détail d'un lot n'est pas un mouvement
      @current = Movement.new(sequence: line[2, 4].to_i, bank_ref: line[10, 21].strip.presence,
                              amount_cents: signed(line[31], line[32, 15]), value_date: date(line[47, 6]),
                              transaction_code: line[53, 8], structured: line[61] == "1",
                              communication: line[62, 53], entry_date: date(line[115, 6]))
      @current.entry_date ||= @current.value_date
      raise Invalid, "mouvement sans date" unless @current.entry_date
      @movements << @current
    when "2"
      return unless @current
      @current.communication += line[10, 53] unless @current.structured
    when "3"
      return unless @current
      @current.counterparty_account = line[10, 37].strip.sub(/\s+[A-Z]{3}\z/, "").presence
      @current.counterparty_name = line[47, 35].strip.presence
      @current.communication += line[82, 43] unless @current.structured
    end
  end

  # Trois décimales : on garde les cents.
  def signed(sign, digits)
    raise Invalid, "montant illisible" unless digits.to_s.match?(/\A\d{15}\z/)
    cents = digits.to_i / 10
    sign == "1" ? -cents : cents
  end

  def date(ddmmyy)
    return nil unless ddmmyy.to_s.match?(/\A\d{6}\z/) && ddmmyy != "000000"
    Date.new(2000 + ddmmyy[4, 2].to_i, ddmmyy[2, 2].to_i, ddmmyy[0, 2].to_i)
  rescue Date::Error
    nil
  end
end
