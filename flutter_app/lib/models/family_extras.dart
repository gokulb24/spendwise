// Family-wide records stored under `families/{id}/...`, shared by members.

/// An item on the shared family shopping list. `families/{id}/shopping`.
class ShoppingItem {
  final String id;
  final String name;
  final String qty; // free text, e.g. "2 kg", optional
  final bool done;
  final String addedBy; // uid
  final String doneBy; // uid, when ticked
  final int at; // ms since epoch, when added

  ShoppingItem({
    required this.id,
    required this.name,
    this.qty = '',
    this.done = false,
    this.addedBy = '',
    this.doneBy = '',
    this.at = 0,
  });

  factory ShoppingItem.fromMap(String id, Map<String, dynamic> m) =>
      ShoppingItem(
        id: id,
        name: (m['name'] ?? '') as String,
        qty: (m['qty'] ?? '') as String,
        done: (m['done'] ?? false) as bool,
        addedBy: (m['addedBy'] ?? '') as String,
        doneBy: (m['doneBy'] ?? '') as String,
        at: ((m['at'] ?? 0) as num).toInt(),
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'qty': qty,
        'done': done,
        'addedBy': addedBy,
        'doneBy': doneBy,
        'at': at,
      };
}

/// A one-off event with its own budget (wedding, trip, festival), whose
/// expenses can span months. `families/{id}/events`.
class FamilyEvent {
  final String id;
  final String name;
  final double budget; // 0 = no budget
  final String start; // yyyy-MM-dd
  final bool closed;

  FamilyEvent({
    required this.id,
    required this.name,
    this.budget = 0,
    required this.start,
    this.closed = false,
  });

  factory FamilyEvent.fromMap(String id, Map<String, dynamic> m) => FamilyEvent(
        id: id,
        name: (m['name'] ?? '') as String,
        budget: ((m['budget'] ?? 0) as num).toDouble(),
        start: (m['start'] ?? '') as String,
        closed: (m['closed'] ?? false) as bool,
      );

  Map<String, dynamic> toMap() =>
      {'name': name, 'budget': budget, 'start': start, 'closed': closed};
}

const List<String> kPolicyTypes = [
  'Life',
  'Health',
  'Vehicle',
  'Home',
  'Term',
  'Other',
];

/// Premium frequency -> months between payments.
const Map<String, int> kPremiumFrequencies = {
  'Monthly': 1,
  'Quarterly': 3,
  'Half-yearly': 6,
  'Yearly': 12,
};

/// An insurance policy with its premium schedule. `families/{id}/policies`.
class Policy {
  final String id;
  final String name; // e.g. "LIC Jeevan Anand"
  final String type; // one of kPolicyTypes
  final String insurer;
  final String policyNo;
  final double premium;
  final String frequency; // key of kPremiumFrequencies
  final String nextDue; // yyyy-MM-dd
  final String insured; // who is covered
  final String nominee;
  final double sumAssured;
  final String note;

  Policy({
    required this.id,
    required this.name,
    this.type = 'Life',
    this.insurer = '',
    this.policyNo = '',
    this.premium = 0,
    this.frequency = 'Yearly',
    required this.nextDue,
    this.insured = '',
    this.nominee = '',
    this.sumAssured = 0,
    this.note = '',
  });

  factory Policy.fromMap(String id, Map<String, dynamic> m) => Policy(
        id: id,
        name: (m['name'] ?? '') as String,
        type: (m['type'] ?? 'Life') as String,
        insurer: (m['insurer'] ?? '') as String,
        policyNo: (m['policyNo'] ?? '') as String,
        premium: ((m['premium'] ?? 0) as num).toDouble(),
        frequency: (m['frequency'] ?? 'Yearly') as String,
        nextDue: (m['nextDue'] ?? '') as String,
        insured: (m['insured'] ?? '') as String,
        nominee: (m['nominee'] ?? '') as String,
        sumAssured: ((m['sumAssured'] ?? 0) as num).toDouble(),
        note: (m['note'] ?? '') as String,
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'type': type,
        'insurer': insurer,
        'policyNo': policyNo,
        'premium': premium,
        'frequency': frequency,
        'nextDue': nextDue,
        'insured': insured,
        'nominee': nominee,
        'sumAssured': sumAssured,
        'note': note,
      };
}

const List<String> kDateTypes = ['Birthday', 'Anniversary', 'Other'];

/// A yearly date to remember (birthday, anniversary). Private to the person
/// who added it: `families/{id}/dates` with an `owner` uid; the app loads and
/// reminds only the signed-in user's own, and the rules allow only the owner.
class FamilyDate {
  final String id;
  final String owner; // uid of the person this date belongs to
  final String name; // "Amma's birthday" or just "Amma"
  final String type; // one of kDateTypes
  final int month; // 1-12
  final int day; // 1-31
  final int? year; // optional, to show age / years

  FamilyDate({
    required this.id,
    this.owner = '',
    required this.name,
    this.type = 'Birthday',
    required this.month,
    required this.day,
    this.year,
  });

  factory FamilyDate.fromMap(String id, Map<String, dynamic> m) => FamilyDate(
        id: id,
        owner: (m['owner'] ?? '') as String,
        name: (m['name'] ?? '') as String,
        type: (m['type'] ?? 'Birthday') as String,
        month: ((m['month'] ?? 1) as num).toInt(),
        day: ((m['day'] ?? 1) as num).toInt(),
        year: (m['year'] as num?)?.toInt(),
      );

  Map<String, dynamic> toMap() => {
        'owner': owner,
        'name': name,
        'type': type,
        'month': month,
        'day': day,
        if (year != null) 'year': year,
      };
}

/// Money one member paid another to settle shared costs.
/// `families/{id}/settlements`.
class Settlement {
  final String id;
  final String from; // member name who paid
  final String to; // member name who received
  final double amount;
  final String date; // yyyy-MM-dd

  Settlement({
    required this.id,
    required this.from,
    required this.to,
    required this.amount,
    required this.date,
  });

  factory Settlement.fromMap(String id, Map<String, dynamic> m) => Settlement(
        id: id,
        from: (m['from'] ?? '') as String,
        to: (m['to'] ?? '') as String,
        amount: ((m['amount'] ?? 0) as num).toDouble(),
        date: (m['date'] ?? '') as String,
      );

  Map<String, dynamic> toMap() =>
      {'from': from, 'to': to, 'amount': amount, 'date': date};
}
