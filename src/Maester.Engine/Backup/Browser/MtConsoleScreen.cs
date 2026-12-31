using System;
using System.Runtime.InteropServices;
using System.Text;

namespace Maester.Engine.Backup.Browser
{
    /// <summary>The styles the browser draws with. Each maps to one SGR sequence in <see cref="MtConsoleScreen"/>.</summary>
    public enum MtStyle : byte
    {
        Normal, Dim, Bar, BarKey, Title, TitleActive, Selected, SelectedInactive, Added, Removed, Gap, Accent, Tab, TabActive, Changed,
        /// <summary>The Maester red outline of a pane, and of the focused pane.</summary>
        Border, BorderFocus,
        /// <summary>The \u25c6 before a title.</summary>
        Diamond,
        /// <summary>The flame logo's rows, top to bottom.</summary>
        Flame0, Flame1, Flame2, Flame3, Flame4,
        /// <summary>The wordmark's gradient, left to right.</summary>
        Word0, Word1, Word2, Word3, Word4, Word5, Word6, Word7,
        /// <summary>The rule under the tabs, and the active tab's stretch of it.</summary>
        TabLine, TabLineActive,
        /// <summary>JSON in the colours of VS Code's Dark+ theme.</summary>
        JsonKey, JsonString, JsonNumber, JsonLiteral, JsonPunctuation,
    }

    /// <summary>
    /// A grid of characters and styles the size of the terminal. The browser draws a whole frame into it; the screen
    /// then writes only the rows that changed. Tests read rows back with <see cref="RowText"/>.
    /// </summary>
    public sealed class MtScreenBuffer
    {
        private char[] _ch;
        private MtStyle[] _st;

        public MtScreenBuffer(int width, int height) { Resize(width, height); }

        public int Width { get; private set; }
        public int Height { get; private set; }

        public void Resize(int width, int height)
        {
            Width = Math.Max(1, width);
            Height = Math.Max(1, height);
            _ch = new char[Width * Height];
            _st = new MtStyle[Width * Height];
            Clear();
        }

        public void Clear()
        {
            for (int i = 0; i < _ch.Length; i++) { _ch[i] = ' '; _st[i] = MtStyle.Normal; }
        }

        /// <summary>Copies another buffer of the same size into this one.</summary>
        public void CopyFrom(MtScreenBuffer other)
        {
            Array.Copy(other._ch, _ch, _ch.Length);
            Array.Copy(other._st, _st, _st.Length);
        }

        public char CharAt(int x, int y) { return _ch[y * Width + x]; }
        public MtStyle StyleAt(int x, int y) { return _st[y * Width + x]; }

        /// <summary>Fills a rectangle with spaces in a style.</summary>
        public void Fill(int x, int y, int w, int h, MtStyle style)
        {
            for (int r = Math.Max(0, y); r < Math.Min(Height, y + h); r++)
                for (int c = Math.Max(0, x); c < Math.Min(Width, x + w); c++)
                {
                    _ch[r * Width + c] = ' ';
                    _st[r * Width + c] = style;
                }
        }

        /// <summary>Writes text at a position, cut at <paramref name="maxWidth"/> columns (and the screen's edge). Returns the columns written.</summary>
        public int Put(int x, int y, string text, MtStyle style, int maxWidth = int.MaxValue)
        {
            if (y < 0 || y >= Height || text == null) return 0;
            int written = 0;
            int i = -1;
            while (++i < text.Length && written < maxWidth)
            {
                int c = x + written;
                if (c >= Width) break;
                char ch = text[i];
                if (char.IsHighSurrogate(ch) && i + 1 < text.Length) { ch = '?'; i++; }
                else if (char.IsSurrogate(ch)) ch = '?';
                else if (char.IsControl(ch)) ch = ch == '\t' ? ' ' : '?';
                // Bidi overrides and other invisible format characters could make a name look like another.
                else if (char.GetUnicodeCategory(ch) == System.Globalization.UnicodeCategory.Format) ch = '?';
                if (c >= 0)
                {
                    _ch[y * Width + c] = ch;
                    _st[y * Width + c] = style;
                }
                written++;
            }
            return written;
        }

        /// <summary>The characters of one row, without trailing spaces.</summary>
        public string RowText(int y)
        {
            return new string(_ch, y * Width, Width).TrimEnd();
        }

        /// <summary>The whole frame as text, one line per row.</summary>
        public override string ToString()
        {
            var sb = new StringBuilder();
            for (int y = 0; y < Height; y++) sb.Append(RowText(y)).Append('\n');
            return sb.ToString();
        }
    }

    public enum MtInputKind { None, Key, Mouse }

    public enum MtMouseAction { None, Press, Release, WheelUp, WheelDown, Drag }

    /// <summary>A key press or a mouse event, decoded from the console's input.</summary>
    public struct MtInput : IEquatable<MtInput>
    {
        public MtInputKind Kind;
        public ConsoleKey Key;
        public char Char;
        public ConsoleModifiers Modifiers;
        public MtMouseAction Mouse;
        public int X;
        public int Y;
        public int Button;

        public static MtInput FromKey(ConsoleKey key, char ch = '\0', ConsoleModifiers mods = 0)
        {
            return new MtInput { Kind = MtInputKind.Key, Key = key, Char = ch, Modifiers = mods };
        }

        public bool Equals(MtInput other) =>
            Kind == other.Kind && Key == other.Key && Char == other.Char && Modifiers == other.Modifiers &&
            Mouse == other.Mouse && X == other.X && Y == other.Y && Button == other.Button;

        public override bool Equals(object obj) => obj is MtInput other && Equals(other);

        public override int GetHashCode() => HashCode.Combine(Kind, Key, Char, Modifiers, Mouse, X, Y, Button);

        public static bool operator ==(MtInput left, MtInput right) => left.Equals(right);

        public static bool operator !=(MtInput left, MtInput right) => !left.Equals(right);
    }

    /// <summary>
    /// Turns console key presses into <see cref="MtInput"/>. Keys that the runtime decodes (arrows, Enter) pass through;
    /// escape sequences it hands over as characters (SGR mouse reports, and every key on Windows when virtual terminal
    /// input is on) are parsed here.
    /// </summary>
    public sealed class MtInputDecoder
    {
        private readonly Func<ConsoleKeyInfo> _read;
        private readonly Func<bool> _available;

        public MtInputDecoder(Func<ConsoleKeyInfo> read, Func<bool> available)
        {
            _read = read;
            _available = available;
        }

        public MtInput Read()
        {
            var k = _read();
            if (k.KeyChar != '\u001b' && k.Key != ConsoleKey.Escape) return FromKeyInfo(k);
            if (!_available()) return MtInput.FromKey(ConsoleKey.Escape, '\u001b');

            var next = _read();
            if (next.KeyChar == '[') return ReadCsi();
            if (next.KeyChar == 'O' && _available())
            {
                char f = _read().KeyChar;
                return SimpleFinal(f);
            }
            // Alt+key.
            var alt = FromKeyInfo(next);
            alt.Modifiers |= ConsoleModifiers.Alt;
            return alt;
        }

        private MtInput ReadCsi()
        {
            var sb = new StringBuilder();
            while (_available())
            {
                char c = _read().KeyChar;
                if (c >= '@' && c <= '~' && !(sb.Length == 0 && c == '<'))
                {
                    return Csi(sb.ToString(), c);
                }
                sb.Append(c);
                if (sb.Length > 32) break;
            }
            return default(MtInput);
        }

        private static MtInput Csi(string param, char final)
        {
            if (param.StartsWith("<", StringComparison.Ordinal) && (final == 'M' || final == 'm'))
            {
                string[] parts = param.Substring(1).Split(';');
                int b, x, y;
                if (parts.Length != 3 || !int.TryParse(parts[0], out b) || !int.TryParse(parts[1], out x) || !int.TryParse(parts[2], out y)) return default(MtInput);
                var input = new MtInput { Kind = MtInputKind.Mouse, X = x - 1, Y = y - 1, Button = b & 3 };
                if ((b & 64) != 0) input.Mouse = (b & 1) == 0 ? MtMouseAction.WheelUp : MtMouseAction.WheelDown;
                else if ((b & 32) != 0) input.Mouse = MtMouseAction.Drag;
                else input.Mouse = final == 'M' ? MtMouseAction.Press : MtMouseAction.Release;
                return input;
            }
            if (final == '~')
            {
                string n = param.Split(';')[0];
                switch (n)
                {
                    case "1": case "7": return MtInput.FromKey(ConsoleKey.Home);
                    case "4": case "8": return MtInput.FromKey(ConsoleKey.End);
                    case "3": return MtInput.FromKey(ConsoleKey.Delete);
                    case "5": return MtInput.FromKey(ConsoleKey.PageUp);
                    case "6": return MtInput.FromKey(ConsoleKey.PageDown);
                    default: break;
                }
                return default(MtInput);
            }
            if (final == 'Z') return MtInput.FromKey(ConsoleKey.Tab, '\t', ConsoleModifiers.Shift);
            return SimpleFinal(final);
        }

        private static MtInput SimpleFinal(char final)
        {
            switch (final)
            {
                case 'A': return MtInput.FromKey(ConsoleKey.UpArrow);
                case 'B': return MtInput.FromKey(ConsoleKey.DownArrow);
                case 'C': return MtInput.FromKey(ConsoleKey.RightArrow);
                case 'D': return MtInput.FromKey(ConsoleKey.LeftArrow);
                case 'H': return MtInput.FromKey(ConsoleKey.Home);
                case 'F': return MtInput.FromKey(ConsoleKey.End);
                default: break;
            }
            return default(MtInput);
        }

        private static MtInput FromKeyInfo(ConsoleKeyInfo k)
        {
            // Windows with virtual terminal input reports Enter, Backspace and Tab as bare characters.
            if (k.Key == 0 || k.Key == ConsoleKey.Packet)
            {
                switch (k.KeyChar)
                {
                    case '\r': case '\n': return MtInput.FromKey(ConsoleKey.Enter, '\r');
                    case '\t': return MtInput.FromKey(ConsoleKey.Tab, '\t');
                    case '\b': case '\u007f': return MtInput.FromKey(ConsoleKey.Backspace, '\b');
                    default: break;
                }
            }
            if (k.KeyChar == '\u007f') return MtInput.FromKey(ConsoleKey.Backspace, '\b');
            return MtInput.FromKey(k.Key, k.KeyChar, k.Modifiers);
        }
    }

    /// <summary>
    /// The real terminal: switches to the alternate screen with mouse reporting on, writes frames, reads input, and
    /// puts everything back on <see cref="Dispose"/>, also after an error.
    /// </summary>
    public sealed class MtConsoleScreen : IDisposable
    {
        private const string Esc = "\u001b";
        private MtScreenBuffer _shown;
        private readonly bool _treatCtrlC;
        private readonly uint _windowsMode;
        private readonly bool _windowsModeSet;
        private bool _disposed;

        public MtConsoleScreen()
        {
            _treatCtrlC = Console.TreatControlCAsInput;
            Console.TreatControlCAsInput = true;
            if (RuntimeInformation.IsOSPlatform(OSPlatform.Windows))
            {
                // Virtual terminal input hands mouse reports over as characters; quick edit would keep the mouse for itself.
                IntPtr handle = GetStdHandle(-10);
                uint mode;
                if (GetConsoleMode(handle, out mode))
                {
                    _windowsMode = mode;
                    const uint VirtualTerminalInput = 0x0200, ExtendedFlags = 0x0080, QuickEdit = 0x0040;
                    _windowsModeSet = SetConsoleMode(handle, (mode | VirtualTerminalInput | ExtendedFlags) & ~QuickEdit);
                }
            }
            Write(Esc + "[?1049h" + Esc + "[?25l" + Esc + "[?1000h" + Esc + "[?1002h" + Esc + "[?1006h" + Esc + "[2J");
            Decoder = new MtInputDecoder(() => Console.ReadKey(true), () => Console.KeyAvailable);
        }

        public MtInputDecoder Decoder { get; private set; }

        public int Width { get { try { return Math.Max(20, Console.WindowWidth); } catch (System.IO.IOException) { return 80; } } }
        public int Height { get { try { return Math.Max(8, Console.WindowHeight); } catch (System.IO.IOException) { return 24; } } }

        /// <summary>True when input is waiting.</summary>
        public bool InputAvailable { get { return Console.KeyAvailable; } }

        /// <summary>Writes the rows of a frame that differ from the last frame written.</summary>
        public void Present(MtScreenBuffer frame)
        {
            bool full = _shown == null || _shown.Width != frame.Width || _shown.Height != frame.Height;
            var sb = new StringBuilder();
            sb.Append(Esc).Append("[?2026h");
            if (full) sb.Append(Esc).Append("[0m").Append(Esc).Append("[2J");
            for (int y = 0; y < frame.Height; y++)
            {
                if (!full && SameRow(_shown, frame, y)) continue;
                sb.Append(Esc).Append('[').Append(y + 1).Append(";1H");
                MtStyle? current = null;
                // The last column of the last row is left alone, so the terminal does not scroll.
                int width = y == frame.Height - 1 ? frame.Width - 1 : frame.Width;
                for (int x = 0; x < width; x++)
                {
                    var st = frame.StyleAt(x, y);
                    if (current != st) { sb.Append(Sgr(st)); current = st; }
                    sb.Append(frame.CharAt(x, y));
                }
            }
            sb.Append(Esc).Append("[0m").Append(Esc).Append("[?2026l");
            Write(sb.ToString());
            if (_shown == null || full) _shown = new MtScreenBuffer(frame.Width, frame.Height);
            _shown.CopyFrom(frame);
        }

        /// <summary>Forgets what is on the screen, so the next <see cref="Present"/> draws every row (after something else wrote to the console).</summary>
        public void Invalidate()
        {
            _shown = null;
        }

        /// <summary>Puts text on the system clipboard through the terminal (OSC 52), where the terminal allows it.</summary>
        public void Copy(string text)
        {
            Write(Esc + "]52;c;" + Convert.ToBase64String(Encoding.UTF8.GetBytes(text ?? string.Empty)) + "\u0007");
        }

        public void Dispose()
        {
            if (_disposed) return;
            _disposed = true;
            Write(Esc + "[?1006l" + Esc + "[?1002l" + Esc + "[?1000l" + Esc + "[0m" + Esc + "[?25h" + Esc + "[?1049l");
            if (_windowsModeSet) SetConsoleMode(GetStdHandle(-10), _windowsMode);
            Console.TreatControlCAsInput = _treatCtrlC;
        }

        private static bool SameRow(MtScreenBuffer a, MtScreenBuffer b, int y)
        {
            for (int x = 0; x < b.Width; x++)
                if (a.CharAt(x, y) != b.CharAt(x, y) || a.StyleAt(x, y) != b.StyleAt(x, y)) return false;
            return true;
        }

        private static void Write(string s)
        {
            var stdout = Console.Out;
            stdout.Write(s);
            stdout.Flush();
        }

        /// <summary>The SGR sequence of a style. Only the 16 basic colours, so every terminal theme keeps its own palette.</summary>
        /// <summary>True when the terminal shows 24-bit colour; the Maester colours then match the dashboard exactly.</summary>
        public static bool TrueColor { get; set; }

        /// <summary>Whether the terminal shows 24-bit colour, by the same rules as Invoke-Maester's dashboard.</summary>
        public static bool DetectTrueColor()
        {
            string colorTerm = Environment.GetEnvironmentVariable("COLORTERM") ?? string.Empty;
            if (colorTerm.Equals("truecolor", StringComparison.OrdinalIgnoreCase) || colorTerm.Equals("24bit", StringComparison.OrdinalIgnoreCase)) return true;
            if (!string.IsNullOrEmpty(Environment.GetEnvironmentVariable("WT_SESSION"))) return true;
            string program = Environment.GetEnvironmentVariable("TERM_PROGRAM") ?? string.Empty;
            foreach (var p in TrueColorPrograms)
            {
                if (program.Equals(p, StringComparison.OrdinalIgnoreCase)) return true;
            }
            return false;
        }

        private static readonly string[] TrueColorPrograms = { "vscode", "iTerm.app", "WezTerm", "WarpTerminal", "ghostty" };
        private static readonly int[] MaesterRed = { 170, 38, 48 };
        private static readonly int[] MaesterAccent = { 255, 106, 61 };
        private static readonly int[] AddedRgb = { 137, 209, 133 };
        private static readonly int[] RemovedRgb = { 244, 135, 113 };
        private static readonly int[] JsonKeyRgb = { 156, 220, 254 };
        private static readonly int[] JsonStringRgb = { 206, 145, 120 };
        private static readonly int[] JsonNumberRgb = { 181, 206, 168 };
        private static readonly int[] JsonLiteralRgb = { 86, 156, 214 };
        private static readonly int[] JsonPunctuationRgb = { 212, 212, 212 };

        // The flame's gradient (top 247,148,29 to bottom 214,40,47) and the wordmark's (229,36,59 > 255,106,61 > 255,181,71).
        private static readonly int[][] FlameRgb = { new[] { 247, 148, 29 }, new[] { 239, 121, 33 }, new[] { 231, 94, 38 }, new[] { 222, 67, 42 }, new[] { 214, 40, 47 } };
        private static readonly int[] FlameAnsi = { 214, 208, 202, 196, 160 };
        private static readonly int[][] WordRgb = { new[] { 229, 36, 59 }, new[] { 236, 56, 59 }, new[] { 244, 76, 60 }, new[] { 251, 96, 61 }, new[] { 255, 117, 63 }, new[] { 255, 138, 66 }, new[] { 255, 160, 68 }, new[] { 255, 181, 71 } };
        private static readonly int[] WordAnsi = { 197, 203, 203, 209, 209, 215, 215, 221 };

        private static string Rgb(int[] c, int fallback, string prefix = "0") =>
            TrueColor ? Esc + "[" + prefix + ";38;2;" + c[0] + ";" + c[1] + ";" + c[2] + "m" : Esc + "[" + prefix + ";38;5;" + fallback + "m";

        internal static string Sgr(MtStyle style)
        {
            switch (style)
            {
                case MtStyle.Border: return Rgb(MaesterRed, 124);
                case MtStyle.BorderFocus: return Rgb(MaesterAccent, 209);
                case MtStyle.Diamond: return Rgb(MaesterAccent, 209, "0;1");
                case MtStyle.Flame0: case MtStyle.Flame1: case MtStyle.Flame2: case MtStyle.Flame3: case MtStyle.Flame4:
                    {
                        int i = style - MtStyle.Flame0;
                        return Rgb(FlameRgb[i], FlameAnsi[i]);
                    }
                case MtStyle.Word0: case MtStyle.Word1: case MtStyle.Word2: case MtStyle.Word3:
                case MtStyle.Word4: case MtStyle.Word5: case MtStyle.Word6: case MtStyle.Word7:
                    {
                        int i = style - MtStyle.Word0;
                        return Rgb(WordRgb[i], WordAnsi[i], "0;1");
                    }
                case MtStyle.Dim: return Esc + "[0;90m";
                case MtStyle.Bar: return Esc + "[0;30;47m";
                case MtStyle.BarKey: return Esc + "[0;1;30;47m";
                case MtStyle.Title: return Esc + "[0;1m";
                case MtStyle.TitleActive: return Rgb(MaesterAccent, 209, "0;1");
                // A dark Maester red behind the selected row, with soft white text that stays easy to read.
                case MtStyle.Selected: return TrueColor ? Esc + "[0;38;2;255;236;230;48;2;84;28;34m" : Esc + "[0;97;48;5;52m";
                case MtStyle.SelectedInactive: return TrueColor ? Esc + "[0;38;2;214;206;204;48;2;46;36;38m" : Esc + "[0;37;48;5;236m";
                // Diff lines in VS Code's softer green and red, which read better on a dark background than the basic ones.
                case MtStyle.Added: return Rgb(AddedRgb, 114);
                case MtStyle.Removed: return Rgb(RemovedRgb, 210);
                case MtStyle.Gap: return Esc + "[0;38;5;215m";
                case MtStyle.Accent: return Rgb(MaesterAccent, 209);
                case MtStyle.Tab: return Esc + "[0;38;5;247m";
                case MtStyle.TabActive: return Esc + "[0;1;97m";
                case MtStyle.TabLine: return Esc + "[0;38;5;238m";
                // VS Code Dark+: keys #9CDCFE, strings #CE9178, numbers #B5CEA8, true/false/null #569CD6, punctuation #D4D4D4.
                case MtStyle.JsonKey: return Rgb(JsonKeyRgb, 117);
                case MtStyle.JsonString: return Rgb(JsonStringRgb, 180);
                case MtStyle.JsonNumber: return Rgb(JsonNumberRgb, 151);
                case MtStyle.JsonLiteral: return Rgb(JsonLiteralRgb, 74);
                case MtStyle.JsonPunctuation: return Rgb(JsonPunctuationRgb, 252);
                case MtStyle.TabLineActive: return Rgb(MaesterAccent, 209, "0;1");
                case MtStyle.Changed: return Esc + "[0;38;5;215m";
                default: return Esc + "[0m";
            }
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr GetStdHandle(int nStdHandle);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
    }
}
