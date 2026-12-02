using System;
using System.Collections.Generic;
using System.Linq;

namespace LumINE.Services.Vyline
{
    public sealed class PeopleFriend
    {
        public string Mid, Name, PicturePath;
    }

    public static class PeopleContactPolicy
    {
        public static List<string> FriendIds(IEnumerable<string> ids, string self)
        {
            return ids.Where(id => !string.IsNullOrEmpty(id) && id.StartsWith("u", StringComparison.Ordinal) && id != self)
                .Distinct(StringComparer.Ordinal).OrderBy(id => id, StringComparer.Ordinal).ToList();
        }

        public static List<PeopleFriend> Snapshot(List<string> requested, List<object> profiles)
        {
            var wanted = new HashSet<string>(requested, StringComparer.Ordinal);
            var received = new HashSet<string>(StringComparer.Ordinal);
            var friends = new Dictionary<string, PeopleFriend>(StringComparer.Ordinal);
            foreach (var raw in profiles)
            {
                var contact = raw as Dictionary<int, object>;
                string mid = Text(contact, 1);
                if (mid == null || !wanted.Contains(mid)) continue;
                received.Add(mid);
                // ContactType is an acquisition method, not a human/bot enum.
                // GROUP (5) can be a human added from a group. Official accounts
                // carry attributes bit 32, or PROMOTION_BOT (8).
                int attributes, type, status;
                bool hasAttributes = int.TryParse(Text(contact, 35), out attributes);
                bool hasType = int.TryParse(Text(contact, 10), out type);
                bool hasStatus = int.TryParse(Text(contact, 11), out status);
                if ((hasAttributes && (attributes & 32) != 0) || (hasType && type == 8) || (hasStatus && status != 1)) continue;
                // Incomplete identity/classification must not accidentally
                // publish an official account as an ordinary person.
                if (!hasAttributes) throw new InvalidOperationException("公式アカウントか判定できない連絡先があるため、Peopleの連絡先は更新しませんでした。");
                string name = Text(contact, 27);
                if (string.IsNullOrWhiteSpace(name)) name = Text(contact, 22);
                if (string.IsNullOrWhiteSpace(name)) continue;
                friends[mid] = new PeopleFriend { Mid = mid, Name = name.Length > 64 ? name.Substring(0, 64) : name, PicturePath = Text(contact, 37) };
            }
            // Don't delete previously synced people after a partial/failed RPC.
            if (!received.SetEquals(wanted)) throw new InvalidOperationException("友だち情報をすべて取得できなかったため、Peopleの連絡先は更新しませんでした。");
            return friends.Values.OrderBy(p => p.Mid, StringComparer.Ordinal).ToList();
        }
        private static string Text(Dictionary<int, object> fields, int id) { object value; return fields != null && fields.TryGetValue(id, out value) && value != null ? value.ToString() : null; }
    }
}
