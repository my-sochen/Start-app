using StartApp.Core;

namespace StartApp.Presentation;

/// <summary>Read-only catalog query for the resource picker. No session, commands, UI or persistence writes.</summary>
public static class ResourcePickerQuery
{
    public sealed record Result(string ItemId, string Name, string Target, int Usage, ItemType Type, bool Added, string? Description = null);
    public sealed record Environment(string Id, string Name, int ItemCount);

    /// <summary>The "סביבות" tab: every environment except the current one, filtered by name, A-Z.</summary>
    public static IEnumerable<Environment> Environments(Store store, string currentWorkspaceId, string search) =>
        store.Workspaces
            .Where(w => w.Id != currentWorkspaceId)
            .Where(w => search.Length == 0 || w.Name.Contains(search, StringComparison.OrdinalIgnoreCase))
            .OrderBy(w => w.Name, StringComparer.OrdinalIgnoreCase)
            .Select(w => new Environment(w.Id, w.Name, w.Items.Select(m => m.ItemId).Distinct().Count()));

    /// <summary>Items of one environment (environmentId given) or the whole catalog (null): original names, exact-identity usage,
    /// search on name and address, stable usage/name ordering. Added marks what the current environment already has.</summary>
    public static IEnumerable<Result> Items(Store store, string? environmentId, string currentWorkspaceId, string search)
    {
        int UsageOf(string itemId) => store.Workspaces.Count(w => w.Items.Any(m => m.ItemId == itemId));
        var inCurrent = store.Workspaces.FirstOrDefault(w => w.Id == currentWorkspaceId)?.Items.Select(m => m.ItemId).ToHashSet() ?? new HashSet<string>();
        // Inside a chosen environment the rows carry that environment's own name and description for the item
        // (agreed 2026-11-29): picking the row copies them to the current environment.
        var memberships = environmentId is null ? new Dictionary<string, Membership>()
            : (store.Workspaces.FirstOrDefault(w => w.Id == environmentId)?.Items ?? new())
                .Where(m => store.Items.ContainsKey(m.ItemId)).GroupBy(m => m.ItemId).ToDictionary(g => g.Key, g => g.First());
        IEnumerable<Item> source = environmentId is null ? store.Items.Values : memberships.Keys.Select(id => store.Items[id]);
        Result Make(Item it)
        {
            memberships.TryGetValue(it.Id, out var m);
            return new Result(it.Id, string.IsNullOrWhiteSpace(m?.Name) ? it.Name : m!.Name!, it.Target, UsageOf(it.Id), it.Type, inCurrent.Contains(it.Id), m?.Description);
        }
        return source.Select(Make)
            .Where(r => search.Length == 0 || r.Name.Contains(search, StringComparison.OrdinalIgnoreCase) || r.Target.Contains(search, StringComparison.OrdinalIgnoreCase))
            .OrderByDescending(r => r.Usage).ThenBy(r => r.Name, StringComparer.OrdinalIgnoreCase);
    }

    /// <summary>The picker's three sections, in the approved order: programs, sites, files, folders (four groups, agreed 2026-11-29).</summary>
    public static IReadOnlyList<(string Title, IReadOnlyList<Result> Rows)> Sections(IEnumerable<Result> rows)
    {
        var list = rows.ToList();
        var sections = new (string, IReadOnlyList<Result>)[]
        {
            ("תוכנות", list.Where(r => r.Type == ItemType.Program).ToList()),
            ("אתרים", list.Where(r => r.Type == ItemType.Link).ToList()),
            ("קבצים", list.Where(r => r.Type == ItemType.File).ToList()),
            ("תיקיות", list.Where(r => r.Type == ItemType.Folder).ToList()),
        };
        return sections.Where(s => s.Item2.Count > 0).ToList();
    }
}
