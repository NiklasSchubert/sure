# What is left of a merchant's name without what banks, card terminals and legal
# forms add to it, so that two spellings of the same name compare as equal.
module Merchant::NameKey
  # Beyond those a bank connection already strips: Klarna, Shopify, Square, Toast, Zeller
  PAYMENT_PREFIX = /\A(?:klarna|pp|sp|tst|zlr|sq|paypal|paypal pte ltd)\s*\*\s*/
  CARD_PREFIX = /\A(?:kartenzahlung|girocard|lastschrift|sepa-lastschrift|eftpos|pos|visa(?: debit)? purchase|(?:debit )?card purchase|visa国内利用(?: vs)?|デビット)[\s:]+/
  WEB_PREFIX = %r{\A(?:https?://)?(?:www\.)?}
  # "REWE SAGT DANKE 43123", "BILLA DANKT 0007114", "ROSSMANN//BERLIN/DE"
  TERMINAL_SUFFIX = %r{(?:\s(?:sagt danke|sagt vielen dank|dankt)\b|//).*\z}
  BRANCH_NUMBER = /(?:#\s*|\b(?:fil(?:iale)?|store|markt|nr|no|terminal)\b[.:\s]*#?\s*(?=\d{2}))\d+/
  CARD_NUMBER = /\b(?:card|karte|kartennr)[.\s]*[x*\d]{4,}|[x*]{2,}\d{2,}/
  DATE_OR_TIME = %r{\b\d{1,2}\.\d{1,2}\.(?:\d{2,4}\b)?|\b\d{1,2}/\d{1,2}(?:/\d{2,4})?\b|\b\d{4}-\d{2}-\d{2}\b|\b\d{1,2}:\d{2}\b}
  # "AMZN MKTP DE*2K45B1", "SPOTIFY P1A2B3C4D5"
  REFERENCE_CODE = /(?:\*\s*|\s(?=\S{8}))(?=\S*\p{Latin})(?=\S*\d\S*\d)[a-z\d]{4,}\z/
  # "EBAY O*12-34567-89012"
  ORDER_NUMBER = /\bo\*[\d-]+/
  LONG_NUMBER = /\b\d{3,}\b/
  JAPANESE_LEGAL_FORM = /株式会社|有限会社|合同会社|\((?:株|有|同)\)/
  LEGAL_FORMS = %w[
    inc llc ltd ll lp llp corp corporation co company gmbh mbh kg kgaa ohg gbr ug ev eg se ag sarl sas bv nv
    sa ab plc pty limited group holdings international intl kk
  ].to_set.freeze
  UMLAUTS = { "ä" => "ae", "ö" => "oe", "ü" => "ue" }.freeze
  # Banks write large kana for small ones and a hyphen for the long vowel mark
  SMALL_KANA = "ァィゥェォッャュョヮ"
  LARGE_KANA = "アイウエオツヤユヨワ"
  LONG_VOWEL = /(?<=\p{Katakana})[-ー−]/

  module_function

  # For comparing word by word.
  def words(name)
    text = strip_additions(MerchantAlias.normalize(name))
    text = text.gsub(/\b(?:\p{L}\.){2,}/) { |initials| initials.delete(".") }.gsub(/['’`´]/, "")
    text = text.gsub("&", " and ").gsub(/(?<=\p{L})\+/, " plus ")
    words = fold_letters(text).gsub(/[^\p{L}\p{M}\p{N}]+/, " ").gsub(LONG_NUMBER, " ").split
    without_legal_form(words).join(" ")
  end

  # The same without spaces, as "Mc Donalds" and "McDonald's" are one name.
  def key(name)
    words(name).delete(" ")
  end

  def strip_additions(text)
    text = text.sub(EnableBankingEntry::Processor::WALLET_PREFIX, "").sub(CARD_PREFIX, "")
    text = text.sub(EnableBankingEntry::Processor::PAYMENT_PROCESSOR_PREFIX, "").sub(PAYMENT_PREFIX, "").sub(WEB_PREFIX, "")
    [ TERMINAL_SUFFIX, ORDER_NUMBER, REFERENCE_CODE, BRANCH_NUMBER, CARD_NUMBER, DATE_OR_TIME, JAPANESE_LEGAL_FORM, /\bs\.p\.a\./ ].reduce(text) do |rest, addition|
      rest.gsub(addition, " ")
    end
  end

  def fold_letters(text)
    latin = text.gsub(/[äöü]/, UMLAUTS).unicode_normalize(:nfd).gsub(/(?<=\p{Latin})\p{Mn}+/, "").unicode_normalize(:nfc)
    latin.gsub(LONG_VOWEL, "").tr(SMALL_KANA, LARGE_KANA)
  end

  def without_legal_form(words)
    kept = words.rindex { |word| !LEGAL_FORMS.include?(word) } || 0
    is_joined = kept.positive? && kept < words.size - 1 && words[kept] == "and"
    is_joined ? without_legal_form(words.first(kept)) : words.first(kept + 1)
  end

  private_class_method :strip_additions, :fold_letters, :without_legal_form
end
