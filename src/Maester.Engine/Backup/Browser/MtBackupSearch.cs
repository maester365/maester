using System;
using System.Collections.Generic;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace Maester.Engine.Backup.Browser
{
    /// <summary>An object a search found, with what matched.</summary>
    public sealed class MtBrowserSearchHit
    {
        public MtBrowserObjectRow Object { get; set; }

        /// <summary>Where the text was found: "name", "key", or the property's dotted path (userPrincipalName).</summary>
        public string Field { get; set; }

        /// <summary>The value that holds the text.</summary>
        public string Value { get; set; }
    }

    /// <summary>
    /// Looks for text in the objects of some types of one backup, on a background thread, so the browser can show what
    /// it finds while it reads. It first matches names and keys (from the manifest, at once), then reads each object and
    /// matches the values of its properties, so a user's UPN or a policy's group ID finds it. Case is ignored.
    /// </summary>
    public sealed class MtBackupSearch : IDisposable
    {
        /// <summary>The most hits kept; the search goes on counting past it.</summary>
        public const int MaxHits = 2000;

        private static readonly char[] EscapedCharacters = { '"', '\\' };
        private readonly MtBackupBrowserModel _model;
        private readonly List<MtBrowserObjectRow> _objects = new List<MtBrowserObjectRow>();
        private readonly CancellationTokenSource _cancel = new CancellationTokenSource();
        private readonly List<MtBrowserSearchHit> _hits = new List<MtBrowserSearchHit>();
        private readonly object _lock = new object();
        private int _searched, _total, _found, _version;
        private volatile bool _done;
        private readonly DateTime _started = DateTime.UtcNow;
        private DateTime _finished;

        public MtBackupSearch(MtBackupBrowserModel model, string snapshotId, IEnumerable<string> types, string query)
        {
            if (model == null) throw new ArgumentNullException(nameof(model));
            _model = model;
            // The object lists come from the model's cache, which only the browser's thread may touch: take them here.
            foreach (var type in types ?? Array.Empty<string>()) _objects.AddRange(model.GetObjects(snapshotId, type));
            _total = _objects.Count;
            Query = query ?? string.Empty;
        }

        public string Query { get; }

        /// <summary>Objects read so far, of <see cref="Total"/>.</summary>
        public int Searched { get { return Volatile.Read(ref _searched); } }

        public int Total { get { return Volatile.Read(ref _total); } }

        /// <summary>Objects that match, also past <see cref="MaxHits"/>.</summary>
        public int Found { get { return Volatile.Read(ref _found); } }

        public bool Done { get { return _done; } }

        /// <summary>Why the search stopped early, or null.</summary>
        public string Error { get; private set; }

        /// <summary>Changes whenever there is something new to show.</summary>
        public int Version { get { return Volatile.Read(ref _version); } }

        public TimeSpan Elapsed { get { return (_done ? _finished : DateTime.UtcNow) - _started; } }

        /// <summary>A copy of the hits so far: name and key matches first, then the rest in the order found.</summary>
        public List<MtBrowserSearchHit> Hits
        {
            get { lock (_lock) { return new List<MtBrowserSearchHit>(_hits); } }
        }

        /// <summary>Starts the search on a background thread.</summary>
        public void Start()
        {
            var token = _cancel.Token;
            Task.Run(() => Search(token), token);
        }

        /// <summary>Runs the search on this thread (tests).</summary>
        public void RunNow()
        {
            Search(_cancel.Token);
        }

        public void Dispose()
        {
            _cancel.Cancel();
            _cancel.Dispose();
        }

        private void Search(CancellationToken token)
        {
            try
            {
                if (Query.Length == 0) return;
                var objects = _objects;

                // Names and keys come from the manifest, so these show at once.
                var matched = new HashSet<MtBrowserObjectRow>();
                foreach (var o in objects)
                {
                    if (token.IsCancellationRequested) return;
                    if (Contains(o.Name)) { Add(o, "name", o.Name); matched.Add(o); }
                    else if (Contains(o.Key)) { Add(o, "key", o.Key); matched.Add(o); }
                }

                // Then each object's properties, on every core: reading the files is most of the time.
                var options = new ParallelOptions { CancellationToken = token, MaxDegreeOfParallelism = Math.Max(1, Environment.ProcessorCount) };
                Parallel.ForEach(objects, options, o =>
                {
                    if (!matched.Contains(o))
                    {
                        var hit = FindInObject(o);
                        if (hit != null) Add(o, hit.Field, hit.Value);
                    }
                    if (Interlocked.Increment(ref _searched) % 200 == 0) Interlocked.Increment(ref _version);
                });
            }
            catch (ObjectDisposedException)
            {
                // The search was replaced while it ran.
            }
            catch (OperationCanceledException)
            {
                // The search was replaced while it ran.
            }
            catch (AggregateException e)
            {
                Error = e.InnerException != null ? e.InnerException.Message : e.Message;
            }
            finally
            {
                _finished = DateTime.UtcNow;
                _done = true;
                Interlocked.Increment(ref _version);
            }
        }

        private bool Contains(string text)
        {
            return !string.IsNullOrEmpty(text) && text.IndexOf(Query, StringComparison.OrdinalIgnoreCase) >= 0;
        }

        private void Add(MtBrowserObjectRow row, string field, string value)
        {
            Interlocked.Increment(ref _found);
            lock (_lock)
            {
                if (_hits.Count < MaxHits) _hits.Add(new MtBrowserSearchHit { Object = row, Field = field, Value = value });
            }
            Interlocked.Increment(ref _version);
        }

        private MtBrowserSearchHit FindInObject(MtBrowserObjectRow row)
        {
            string envelope;
            try { envelope = _model.ReadEnvelopeUncached(row.Sha256); }
            catch (System.IO.IOException) { return null; }
            catch (UnauthorizedAccessException) { return null; }
            catch (ArgumentException) { return null; }
            if (string.IsNullOrEmpty(envelope)) return null;
            // Most objects don't hold the text at all: skip parsing them. Escaped characters in the JSON can hide a
            // match from this test, which only costs a miss on text with quotes, backslashes or non-ASCII escapes.
            if (envelope.IndexOf(Query, StringComparison.OrdinalIgnoreCase) < 0 && Query.IndexOfAny(EscapedCharacters) < 0 && !envelope.Contains("\\u")) return null;
            try
            {
                using (var doc = MtBackupJson.Parse(envelope))
                {
                    JsonElement obj;
                    if (!doc.RootElement.TryGetProperty("object", out obj)) return null;
                    return Walk(obj, string.Empty, 0);
                }
            }
            catch (JsonException)
            {
                return null;
            }
        }

        private MtBrowserSearchHit Walk(JsonElement value, string path, int depth)
        {
            if (depth > 64) return null;
            switch (value.ValueKind)
            {
                case JsonValueKind.Object:
                    foreach (var p in value.EnumerateObject())
                    {
                        var hit = Walk(p.Value, path.Length == 0 ? p.Name : path + "." + p.Name, depth + 1);
                        if (hit != null) return hit;
                    }
                    return null;
                case JsonValueKind.Array:
                    int i = 0;
                    foreach (var item in value.EnumerateArray())
                    {
                        var hit = Walk(item, path + "[" + i + "]", depth + 1);
                        if (hit != null) return hit;
                        i++;
                    }
                    return null;
                case JsonValueKind.String:
                    string s = value.GetString();
                    return Contains(s) ? new MtBrowserSearchHit { Field = path, Value = s } : null;
                case JsonValueKind.Number:
                    string n = value.GetRawText();
                    return Contains(n) ? new MtBrowserSearchHit { Field = path, Value = n } : null;
                default:
                    return null;
            }
        }
    }
}
