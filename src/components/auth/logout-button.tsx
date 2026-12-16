"use client";

import { useState } from "react";
import { LogOut } from "lucide-react";

type LogoutButtonProps = {
  className?: string;
  label?: string;
};

export default function LogoutButton({
  className = "",
  label = "Sign out",
}: LogoutButtonProps) {
  const [loading, setLoading] = useState(false);

  return (
    <form action="/auth/logout" method="POST">
      <button
        type="submit"
        disabled={loading}
        onClick={() => setLoading(true)}
        className={className}
      >
        <LogOut size={17} aria-hidden="true" />
        <span>{loading ? "Signing out..." : label}</span>
      </button>
    </form>
  );
}