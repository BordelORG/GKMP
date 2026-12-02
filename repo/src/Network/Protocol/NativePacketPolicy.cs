namespace GraveyardKeeperCoop.Network
{
    /// <summary>
    /// Native snapshot lanes that remain valid after the reliable transport is
    /// negotiated. Steam does not report a packet's original send mode on receive.
    /// Membership, compatibility, and payload validation remain the caller's job.
    /// </summary>
    internal static class NativePacketPolicy
    {
        internal static bool IsUnreliable(Op op, bool isBuildingPreview = false)
        {
            switch (op)
            {
                case Op.Ping:
                case Op.Pong:
                case Op.PlayerPosition:
                case Op.PlayerState:
                case Op.PlayerVisualSync:
                case Op.TimeSync:
                case Op.WorldEntryBarrier:
                case Op.WorkIndicatorSync:
                case Op.WGOTransformSync:
                case Op.NpcVisualSync:
                case Op.FishingPresentation:
                // GKMP: intro skip progress is sent unreliable while a player holds the skip key.
                // Without it here the host dropped every progress packet once the reliable channel
                // was up, timed the skip out and granted it again, over and over.
                case Op.IntroSkipState:
                    return true;
                case Op.SpawnSync:
                    return isBuildingPreview;
                default:
                    return false;
            }
        }
    }
}

