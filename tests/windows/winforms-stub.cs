// A stand-in for the parts of Windows Forms that YouTubeMP3.ps1 uses, so the REAL script (startup, buttons, dialogs)
// can run under PowerShell on Linux. Every control is a "dynamic" object that remembers its properties and event handlers.
// It checks the script's logic, not how it looks.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Dynamic;

namespace StubUI
{
    public static class V
    {
        // PowerShell's "no output" value, found by name so no extra assembly reference is needed
        public static object Void = Find();
        static object Find()
        {
            foreach (var asm in AppDomain.CurrentDomain.GetAssemblies())
            {
                var t = asm.GetType("System.Management.Automation.Internal.AutomationNull");
                if (t == null) continue;
                var p = t.GetProperty("Value");
                if (p != null) return p.GetValue(null);
                var f = t.GetField("Value");
                if (f != null) return f.GetValue(null);
            }
            return null;
        }
    }

    public static class UiLog
    {
        public static List<string> Messages = new List<string>();      // every MessageBox text
        public static Queue<object> Answers = new Queue<object>();     // what the next MessageBoxes answer (default OK)
        public static List<string> Balloons = new List<string>();
        public static Action<Stub> OnShowDialog;                       // lets a test act inside a dialog
        public static object RunTarget;                                // the form given to Application.Run
        public static List<Stub> Created = new List<Stub>();
    }

    public class Coll : DynamicObject, IEnumerable
    {
        public List<object> L = new List<object>();
        public Stub Owner;
        public string Mode = "";
        public IEnumerator GetEnumerator() { return new List<object>(L).GetEnumerator(); }
        public override bool TryGetMember(GetMemberBinder b, out object r)
        {
            if (b.Name.Equals("Count", StringComparison.OrdinalIgnoreCase)) { r = L.Count; return true; }
            r = null; return false;
        }
        public override bool TryGetIndex(GetIndexBinder b, object[] idx, out object r) { r = L[Convert.ToInt32(idx[0])]; return true; }
        public override bool TryInvokeMember(InvokeMemberBinder b, object[] a, out object r)
        {
            r = V.Void;
            switch (b.Name.ToLowerInvariant())
            {
                case "add":
                    object item = a[0];
                    if (a[0] is string && (Mode == "menu" || Mode == "subitems" || Mode == "columns"))
                    {
                        var s = new Stub(); s.Set("Text", a[0]); item = s;
                    }
                    L.Add(item);
                    var st = item as Stub; if (st != null && Mode != "selected") st.__parent = this;
                    if (Mode == "menu") r = item;           // like WinForms: Controls.Add / Items.Add give back nothing we use
                    return true;
                case "addrange": foreach (var o in (IEnumerable)a[0]) L.Add(o); return true;
                case "clear": L.Clear(); return true;
                case "remove": L.Remove(a[0]); var rs = a[0] as Stub; if (rs != null) rs.__parent = null; return true;
                case "removeat": L.RemoveAt(Convert.ToInt32(a[0])); return true;
                case "indexof": r = L.IndexOf(a[0]); return true;
                case "contains": r = L.Contains(a[0]); return true;
            }
            return true;
        }
    }

    public class Stub : DynamicObject
    {
        public string __kind;
        public Dictionary<string, object> __p = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase);
        public Dictionary<string, List<object>> __h = new Dictionary<string, List<object>>(StringComparer.OrdinalIgnoreCase);
        public Coll __parent;
        static readonly HashSet<string> CollNames = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "Controls", "Items", "Columns", "SubItems", "SelectedItems", "DropDownItems" };

        public Stub(params object[] args) { __kind = GetType().Name; UiLog.Created.Add(this); Init(args); }
        protected virtual void Init(object[] args) { }
        public void Set(string n, object v) { __p[n] = v; }

        public override bool TryGetMember(GetMemberBinder b, out object r)
        {
            string n = b.Name;
            if (__p.TryGetValue(n, out r)) return true;
            switch (n.ToLowerInvariant())
            {
                case "text": r = ""; return true;
                case "value": r = __kind == "DateTimePicker" ? (object)DateTime.Now : 0m; return true;
                case "minimum": r = 0m; return true;
                case "maximum": r = 100m; return true;
                case "checked": case "multiline": r = false; return true;
                case "enabled": case "visible": r = true; return true;
                case "selecteditem": case "tag": r = null; return true;
                case "selectedindex": r = -1; return true;
                case "windowstate": r = System.Windows.Forms.FormWindowState.Normal; return true;
                case "listview": r = (__parent != null && __parent.Mode == "listview") ? (object)__parent.Owner : null; return true;
            }
            if (CollNames.Contains(n))
            {
                var c = new Coll { Owner = this };
                if (n == "SubItems") c.Mode = "subitems";
                else if (n == "Columns") c.Mode = "columns";
                else if (n == "SelectedItems") c.Mode = "selected";
                else if (n == "Items" && __kind == "ContextMenuStrip") c.Mode = "menu";
                else if (n == "Items" && __kind == "ListView") c.Mode = "listview";
                __p[n] = c; r = c; return true;
            }
            var child = new Stub(); __p[n] = child; r = child; return true;
        }

        public override bool TrySetMember(SetMemberBinder b, object v)
        {
            string n = b.Name;
            if (n.Equals("SelectedItem", StringComparison.OrdinalIgnoreCase) && __kind == "ComboBox")
            {
                object items; bool has = false;
                if (v != null && __p.TryGetValue("Items", out items)) has = ((Coll)items).L.Contains(v);
                __p["SelectedItem"] = has ? v : null; return true;
            }
            if (n.Equals("SelectedIndex", StringComparison.OrdinalIgnoreCase) && __kind == "ComboBox")
            {
                object items; int i = Convert.ToInt32(v);
                if (__p.TryGetValue("Items", out items) && i >= 0 && i < ((Coll)items).L.Count) __p["SelectedItem"] = ((Coll)items).L[i];
                __p["SelectedIndex"] = i; return true;
            }
            if (n.Equals("Value", StringComparison.OrdinalIgnoreCase) && __kind == "NumericUpDown")
            {
                decimal d = Convert.ToDecimal(v), mn = 0m, mx = 100m; object o;
                if (__p.TryGetValue("Minimum", out o)) mn = Convert.ToDecimal(o);
                if (__p.TryGetValue("Maximum", out o)) mx = Convert.ToDecimal(o);
                __p["Value"] = Math.Max(mn, Math.Min(mx, d)); return true;
            }
            __p[n] = v; return true;
        }

        public override bool TryInvokeMember(InvokeMemberBinder b, object[] a, out object r)
        {
            string n = b.Name; r = V.Void;
            if (n.StartsWith("Add_", StringComparison.OrdinalIgnoreCase))
            {
                string ev = n.Substring(4); List<object> l;
                if (!__h.TryGetValue(ev, out l)) __h[ev] = l = new List<object>();
                l.Add(a[0]); return true;
            }
            switch (n.ToLowerInvariant())
            {
                case "showdialog":
                    if (UiLog.OnShowDialog != null) UiLog.OnShowDialog(this);
                    r = System.Windows.Forms.DialogResult.OK; return true;
                case "show": __p["Visible"] = true; return true;
                case "hide": __p["Visible"] = false; return true;
                case "showballoontip": UiLog.Balloons.Add(String.Join("|", a)); return true;
                case "gethicon": r = IntPtr.Zero; return true;
                case "tobitmap": r = new Stub(); return true;
                case "remove": if (__parent != null) { __parent.L.Remove(this); __parent = null; } return true;
            }
            return true;
        }
    }

    public class ListViewItemBase : Stub
    {
        public ListViewItemBase(params object[] a) : base(a) { }
        protected override void Init(object[] args)
        {
            var c = new Coll { Owner = this, Mode = "subitems" };
            var first = new Stub(); first.Set("Text", args.Length > 0 ? args[0] : "");
            c.L.Add(first); __p["SubItems"] = c;
        }
    }
}

namespace System.Windows.Forms
{
    public enum DialogResult { None, OK, Cancel, Abort, Retry, Ignore, Yes, No }
    public enum FormWindowState { Normal, Minimized, Maximized }
    public enum CloseReason { None, WindowsShutDown, MdiFormClosing, UserClosing, TaskManagerClosing, FormOwnerClosing, ApplicationExitCall }
    public enum ToolTipIcon { None, Info, Warning, Error }
    public enum MessageBoxButtons { OK, OKCancel, AbortRetryIgnore, YesNoCancel, YesNo, RetryCancel }
    public enum MessageBoxIcon { None = 0, Error = 16, Question = 32, Warning = 48, Information = 64 }
    public enum Keys { None = 0, Delete = 46 }
    public enum DateTimePickerFormat { Long = 1, Short = 2, Time = 4, Custom = 8 }

    public static class Cursors
    {
        public static object Default = "Default"; public static object Hand = "Hand"; public static object WaitCursor = "WaitCursor";
    }
    public static class Application
    {
        public static void EnableVisualStyles() { }
        public static void Run(object form) { StubUI.UiLog.RunTarget = form; }
    }
    public static class MessageBox
    {
        public static DialogResult Show(params object[] a)
        {
            StubUI.UiLog.Messages.Add(a.Length > 0 ? Convert.ToString(a[0]) : "");
            if (StubUI.UiLog.Answers.Count > 0) return (DialogResult)StubUI.UiLog.Answers.Dequeue();
            return DialogResult.OK;
        }
    }
    public class WorkArea { public int Height = 1000; public int Width = 1600; }
    public class Screen { public static Screen PrimaryScreen = new Screen(); public WorkArea WorkingArea = new WorkArea(); }

    public class Form : StubUI.Stub { }
    public class Panel : StubUI.Stub { }
    public class Label : StubUI.Stub { }
    public class TextBox : StubUI.Stub { }
    public class Button : StubUI.Stub { }
    public class ComboBox : StubUI.Stub { }
    public class CheckBox : StubUI.Stub { }
    public class NumericUpDown : StubUI.Stub { }
    public class DateTimePicker : StubUI.Stub { }
    public class ListView : StubUI.Stub { }
    public class FlowLayoutPanel : StubUI.Stub { }
    public class ContextMenuStrip : StubUI.Stub { }
    public class ToolStripSeparator : StubUI.Stub { }
    public class NotifyIcon : StubUI.Stub { }
    public class Timer : StubUI.Stub { }
    public class PictureBox : StubUI.Stub { }
    public class ProgressBar : StubUI.Stub { }
    public class FolderBrowserDialog : StubUI.Stub { }
    public class Padding : StubUI.Stub { }
    public class ListViewItem : StubUI.ListViewItemBase { }
}

namespace System.Drawing.Drawing2D
{
    public enum SmoothingMode { AntiAlias = 4 }
}
