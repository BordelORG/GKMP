using System;
using System.Collections.Generic;
using System.Linq;
using BepInEx.Logging;

namespace GraveyardKeeperCoop.Utils
{
    /// <summary>
    /// GKMP: a log call must never break game logic. BepInEx forwards every log line to its
    /// listeners synchronously and lets their exceptions escape into the caller. When the disk
    /// is full, the disk listener's FileStream fails once and then throws
    /// "array too small. numBytes/offset wrong." on every later write, so each LogInfo inside a
    /// sync handler aborted that handler halfway (lost autopsy meat, duplicated bodies, an
    /// invisible partner). Each listener is wrapped: a failing one is switched off after a
    /// single report and the others keep working.
    /// </summary>
    internal static class SafeLogListeners
    {
        private sealed class Guard : ILogListener
        {
            private readonly ILogListener inner;
            private bool failed;
            [ThreadStatic] private static bool reporting;

            public Guard(ILogListener inner) { this.inner = inner; }

            public void LogEvent(object sender, LogEventArgs eventArgs)
            {
                if (failed) return;
                try
                {
                    inner.LogEvent(sender, eventArgs);
                }
                catch (Exception ex)
                {
                    failed = true;
                    if (reporting) return;
                    reporting = true;
                    try
                    {
                        UnityEngine.Debug.LogError(
                            $"[GKMP] Log output {inner.GetType().Name} failed and was switched off " +
                            $"(is the disk full?): {ex.GetType().Name}: {ex.Message}");
                    }
                    catch { }
                    finally { reporting = false; }
                }
            }

            public void Dispose()
            {
                try { inner.Dispose(); } catch { }
            }
        }

        public static void Install()
        {
            try
            {
                ICollection<ILogListener> listeners = Logger.Listeners;
                List<ILogListener> unwrapped = listeners.Where(l => !(l is Guard)).ToList();
                foreach (ILogListener listener in unwrapped)
                {
                    listeners.Remove(listener);
                    listeners.Add(new Guard(listener));
                }
                UnityEngine.Debug.Log($"[GKMP] Guarded {unwrapped.Count} log output(s) against write failures");
            }
            catch (Exception ex)
            {
                UnityEngine.Debug.LogWarning("[GKMP] Could not guard log listeners: " + ex.Message);
            }
        }
    }
}
