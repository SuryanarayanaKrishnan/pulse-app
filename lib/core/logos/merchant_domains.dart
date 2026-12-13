import '../../data/models.dart';
import '../engine/merchants.dart';

/// The website of each well-known shop Pulse recognises, used only to fetch
/// its logo. The key is the merchant dictionary's display name, so a payment
/// is matched on the phone first; a shop Pulse does not recognise has no
/// entry, sends nothing and keeps its initials mark.
///
/// Health merchants (pharmacies, clinics, hospitals) are left out on
/// purpose: asking a logo service for a clinic's logo would tell it where
/// someone gets care. Generic entries (Salary, Transfer, Bank fees) and names
/// that are ambiguous worldwide (Zoom, Viva, Ejari) are left out too.
const merchantDomains = <String, String>{
  // Rides, roads and fuel
  'Careem Food': 'careem.com',
  'Careem': 'careem.com',
  'Uber Eats': 'ubereats.com',
  'Uber': 'uber.com',
  'Salik': 'salik.ae',
  'RTA': 'rta.ae',
  'ENOC': 'enoc.com',
  'ADNOC': 'adnoc.ae',
  'Emarat': 'emarat.ae',
  // Utilities and phone
  'DEWA': 'dewa.gov.ae',
  'SEWA': 'sewa.gov.ae',
  'FEWA': 'fewa.gov.ae',
  'AADC': 'aadc.ae',
  'Empower': 'empower.ae',
  'e&': 'eand.com',
  'du': 'du.ae',
  'Virgin Mobile': 'virginmobile.ae',
  'Dubai Municipality': 'dm.gov.ae',
  // Pay later
  'Tabby': 'tabby.ai',
  'Tamara': 'tamara.co',
  // Groceries
  'Carrefour': 'carrefouruae.com',
  'Lulu': 'luluhypermarket.com',
  'Spinneys': 'spinneys.com',
  'Waitrose': 'waitrose.ae',
  'Choithrams': 'choithrams.com',
  'Union Coop': 'unioncoop.ae',
  'Al Maya': 'almaya.ae',
  'Kibsons': 'kibsons.com',
  'InstaShop': 'instashop.com',
  'Grandiose': 'grandiose.ae',
  // Food and coffee
  'Talabat': 'talabat.com',
  'Deliveroo': 'deliveroo.ae',
  'Noon Food': 'noon.com',
  'Zomato': 'zomato.com',
  'Starbucks': 'starbucks.com',
  "McDonald's": 'mcdonalds.com',
  'KFC': 'kfc.com',
  'Burger King': 'bk.com',
  'Costa Coffee': 'costa.co.uk',
  'Tim Hortons': 'timhortons.com',
  "Dunkin'": 'dunkindonuts.com',
  'Pizza Hut': 'pizzahut.com',
  "Domino's": 'dominos.com',
  'Shake Shack': 'shakeshack.com',
  'Subway': 'subway.com',
  // Subscriptions
  'Netflix': 'netflix.com',
  'Spotify': 'spotify.com',
  'Apple': 'apple.com',
  'Google': 'google.com',
  'Shahid': 'shahid.mbc.net',
  'OSN+': 'osnplus.com',
  'Anghami': 'anghami.com',
  'Disney+': 'disneyplus.com',
  'Amazon Prime': 'primevideo.com',
  'OpenAI': 'openai.com',
  'Microsoft': 'microsoft.com',
  'Adobe': 'adobe.com',
  // Shopping
  'Noon': 'noon.com',
  'Amazon.ae': 'amazon.ae',
  'Namshi': 'namshi.com',
  'IKEA': 'ikea.com',
  'Home Centre': 'homecentre.com',
  'Sharaf DG': 'sharafdg.com',
  'Jumbo Electronics': 'jumbo.ae',
  'H&M': 'hm.com',
  'Zara': 'zara.com',
  'Max Fashion': 'maxfashion.com',
  'Centrepoint': 'centrepointstores.com',
  'Ounass': 'ounass.ae',
  'Shein': 'shein.com',
  'AliExpress': 'aliexpress.com',
  // Travel and going out
  'Emirates Airline': 'emirates.com',
  'Etihad Airways': 'etihad.com',
  'flydubai': 'flydubai.com',
  'Air Arabia': 'airarabia.com',
  'Booking.com': 'booking.com',
  'Airbnb': 'airbnb.com',
  'Agoda': 'agoda.com',
  'Expedia': 'expedia.com',
  'VOX Cinemas': 'voxcinemas.com',
  'Reel Cinemas': 'reelcinemas.com',
  'Platinumlist': 'platinumlist.net',
  'Dubai Parks': 'dubaiparksandresorts.com',
  // School
  'GEMS Education': 'gemseducation.com',
};

/// Well-known UAE shops the category dictionary does not carry yet, matched
/// on the cleaned descriptor by whole phrase. Logo-only: this never changes
/// a payment's category or name, it only chooses whose logo a row shows.
/// Longest phrase wins, so "DUBAI TAXI" beats the dictionary's RTA and
/// "PARKIN" is not RTA. Health merchants stay out (privacy, above).
const merchantLogoAliases = <String, String>{
  'AL BAIK': 'albaik.com',
  'NANDOS': 'nandos.com',
  "NANDO'S": 'nandos.com',
  'FIVE GUYS': 'fiveguys.com',
  'PICKL': 'eatpickl.com',
  'CHEESECAKE FACTORY': 'thecheesecakefactory.com',
  'KRISPY KREME': 'krispykreme.com',
  'CINNABON': 'cinnabon.com',
  'BASKIN ROBBINS': 'baskinrobbins.com',
  'HARDEES': 'hardees.com',
  "HARDEE'S": 'hardees.com',
  'TEXAS CHICKEN': 'texaschicken.com',
  'WAGAMAMA': 'wagamama.com',
  'DIN TAI FUNG': 'dintaifung.com',
  'PAUL CAFE': 'paul.fr',
  'ARABICA': 'arabica.coffee',
  'WEST ZONE': 'westzonegroup.com',
  'NESTO': 'nestogroup.com',
  'GEANT': 'geant.ae',
  'ASWAAQ': 'aswaaq.ae',
  'AL ADIL': 'aladilgroup.com',
  'SHARJAH COOP': 'sharjahcoop.ae',
  'ABU DHABI COOP': 'adcoop.com',
  'SEPHORA': 'sephora.ae',
  'ADIDAS': 'adidas.ae',
  'NIKE': 'nike.ae',
  'MANGO': 'mango.com',
  'SPLASH': 'splashfashions.com',
  'REDTAG': 'redtagstores.com',
  'BRANDS FOR LESS': 'brandsforless.com',
  'DAISO': 'daiso.com',
  'MINISO': 'miniso.com',
  'VIRGIN MEGASTORE': 'virginmegastore.ae',
  'DECATHLON': 'decathlon.ae',
  'ACE HARDWARE': 'aceuae.com',
  'DANUBE HOME': 'danubehome.com',
  'PAN HOME': 'panhomestores.com',
  'PARKIN': 'parkin.ae',
  'DUBAI TAXI': 'dtc.gov.ae',
  'HALA TAXI': 'halaride.com',
  'BOLT': 'bolt.eu',
  'EPPCO': 'eppco.com',
  'CAFU': 'cafu.com',
  'WASHMEN': 'washmen.com',
  'JUSTLIFE': 'justlife.com',
  'YOUTUBE': 'youtube.com',
  'ANTHROPIC': 'anthropic.com',
  'CANVA': 'canva.com',
  'NOTION': 'notion.so',
  'DUOLINGO': 'duolingo.com',
  'GYMNATION': 'gymnation.com',
  'FITNESS FIRST': 'fitnessfirst.com',
  'TESLA': 'tesla.com',
  'WISE': 'wise.com',
  'BOTIM': 'botim.me',
  'EMIRATES NBD': 'emiratesnbd.com',
  'MASHREQ': 'mashreq.com',
  'WIO': 'wio.io',
  'POSTPAY': 'postpay.io',
  'SPOTII': 'spotii.com',
  'DUBAI DUTY FREE': 'dubaidutyfree.com',
  'GLOBAL VILLAGE': 'globalvillage.ae',
  'IMG WORLDS': 'imgworlds.com',
  'SKI DUBAI': 'skidubai.com',
  'ATLANTIS': 'atlantis.com',
  'EMAAR': 'emaar.com',
  'NAKHEEL': 'nakheel.com',
  'DAMAC': 'damacproperties.com',
  'AL FUTTAIM': 'alfuttaim.com',
  'AGMC': 'agmc.com',
  'APPLEBEES': 'applebees.com',
  "APPLEBEE'S": 'applebees.com',
  'LULU EXCHANGE': 'luluexchange.com',
  'AMAZON WEB SERVICES': 'aws.amazon.com',
  'ZOOM VIDEO': 'zoom.com',
  'البيك': 'albaik.com',
  'ناندوز': 'nandos.com',
  'سيفورا': 'sephora.ae',
  'أديداس': 'adidas.ae',
  'اديداس': 'adidas.ae',
};

/// Lookalikes that must never wear another shop's logo: a wrong logo is
/// worse than initials. Checked before aliases and the dictionary.
const _logoTraps = <String>[
  'COSTA CRUISES',
  'SUBWAY STATION',
  'BOOTS SHOES',
  'MAX RESTAURANT',
  'VIVA TELECOM',
  'APPLE PHARMACY',
];

bool _wholePhrase(String text, String phrase) =>
    RegExp('(?<![A-Z0-9])${RegExp.escape(phrase)}(?![A-Z0-9])').hasMatch(text);

/// The website whose logo stands for [merchant], or null when there is none
/// to fetch: an unknown shop, a health merchant, or a move of money.
String? merchantLogoDomain(String merchant, SpendCategory category) {
  if (category.isTransfer || category.id == 'health') return null;
  final cleaned = cleanDescriptor(latinBrands(merchant));
  if (_logoTraps.any((t) => _wholePhrase(cleaned, t))) return null;
  String? best;
  var bestLen = 0;
  for (final e in merchantLogoAliases.entries) {
    if (e.key.length > bestLen && _wholePhrase(cleaned, e.key)) {
      best = e.value;
      bestLen = e.key.length;
    }
  }
  if (best != null) return best;
  final entry = matchEntry(merchant);
  if (entry == null || entry.category == 'health') return null;
  return merchantDomains[entry.name];
}
