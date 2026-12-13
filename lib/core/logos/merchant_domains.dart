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

/// The website whose logo stands for [merchant], or null when there is none
/// to fetch: an unknown shop, a health merchant, or a move of money.
String? merchantLogoDomain(String merchant, SpendCategory category) {
  if (category.isTransfer || category.id == 'health') return null;
  final entry = matchEntry(merchant);
  if (entry == null || entry.category == 'health') return null;
  return merchantDomains[entry.name];
}
